-- Deterministic replays: InputFrame encoding, run-length compression, the
-- replay runner and recordings (G1 plan §7, §8).
--
-- Replay table (data only; fixtures in tests/fixtures/replays/):
--   {
--     format = 1, name = "...", description = "...",
--     arena = "g1_arena", seed = 1,
--     arena_id = "8 hex",      -- optional for config arenas (legacy G1
--                              -- headers), required for level-format arenas
--     player_level = 0..3,     -- optional; default tuning.arena_player_level
--     tuning_id = "8 hex", tuning_version = 1, debug_tuned = false,
--     checkpoint_every = 60,
--     frames = { { "U.PR..", 12 }, ... },   -- run-length encoded frame codes
--     checkpoints = { { 60, "8 hex" }, ... }, -- state hash at those ticks
--   }
-- A frame code has 3 characters per player (P1 then P2): direction
-- (U, D, L, R or "."), fire held (F or "."), fire pressed (P or ".").
--
-- Stage replays (G4_PLAN §15.6, C5) carry, instead of arena/arena_id:
--     stage = 1..50,           -- campaign level levels/NN.lua
--     players = 1 | 2,
--     stage_id = "8 hex",      -- required: src/sim/level.stage_id
-- A 1P stage replay must not contain any P2 input.
--
-- G5 header fields (G5_PLAN §7.1, additive: the format stays 1):
--     rules = 1 | 2 | 3,       -- optional; absent means 1 (the frozen G4
--                              -- behaviour); validated by src/sim/rules.lua.
--                              -- Arena replays must not carry it; 2 and 3 need
--                              -- `stage` (3 = rules 2 + the G6 friendly-fire
--                              -- stun, derived from the inputs alone)
--     carry = { [slot] = { lives, score, level, kills = {4}, pickups } },
--                              -- optional, rules 2 and 3; keys exactly the
--                              -- participating slots; excludes player_level
--     item_kinds = { "helmet", ... },  -- optional, rules 2 and 3; <= 3 kinds
-- A rules-1 stage replay contains neither carry nor item_kinds.

local sim = require("src.sim.sim")
local arena_mod = require("src.sim.arena")
local level = require("src.sim.level")
local world_mod = require("src.sim.world")
local rules_mod = require("src.sim.rules")
local tuning_mod = require("src.sim.tuning")
local campaign = require("src.sim.campaign")
local stun = require("src.sim.stun")

local M = {}

M.FORMAT = 1

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

local function is_hex8(v)
  return type(v) == "string" and v:match("^%x%x%x%x%x%x%x%x$") ~= nil
end

-- True for a stage (campaign) replay.
function M.is_stage(replay)
  return replay.stage ~= nil
end

-- A short label of the battlefield of a replay, for messages.
function M.battlefield(replay)
  if M.is_stage(replay) then
    return ("stage %02d %dP"):format(replay.stage, replay.players)
  end
  return "arena " .. tostring(replay.arena)
end

local DIR_TO_CODE = { up = "U", down = "D", left = "L", right = "R" }
local CODE_TO_DIR = { U = "up", D = "down", L = "left", R = "right" }

-- Encodes an InputFrame (players 1 and 2) as a 6-character code.
function M.encode_frame(frame)
  local parts = {}
  for p = 1, 2 do
    local f = frame and frame[p] or {}
    parts[#parts + 1] = (DIR_TO_CODE[f.dir] or ".")
      .. (f.fire and "F" or ".")
      .. (f.fire_pressed and "P" or ".")
  end
  return table.concat(parts)
end

-- Decodes a 6-character frame code into an InputFrame. Raises on bad input.
function M.decode_frame(code)
  assert(type(code) == "string" and #code == 6, "replay: frame code must have 6 characters")
  local frame = {}
  for p = 1, 2 do
    local d, f, pr =
      code:sub(p * 3 - 2, p * 3 - 2), code:sub(p * 3 - 1, p * 3 - 1), code:sub(p * 3, p * 3)
    assert(d == "." or CODE_TO_DIR[d], "replay: bad direction code " .. d)
    assert(f == "." or f == "F", "replay: bad fire code " .. f)
    assert(pr == "." or pr == "P", "replay: bad press code " .. pr)
    frame[p] = { dir = CODE_TO_DIR[d], fire = f == "F", fire_pressed = pr == "P" }
  end
  return frame
end

-- Run-length compression of a list of frame codes.
function M.compress(codes)
  local runs = {}
  for _, c in ipairs(codes) do
    local last = runs[#runs]
    if last and last[1] == c then
      last[2] = last[2] + 1
    else
      runs[#runs + 1] = { c, 1 }
    end
  end
  return runs
end

-- Expands runs into a list of frame codes.
function M.expand(runs)
  local codes = {}
  for i, r in ipairs(runs) do
    assert(type(r) == "table" and type(r[1]) == "string", "replay: bad run " .. i)
    assert(type(r[2]) == "number" and r[2] >= 1 and r[2] == math.floor(r[2]), "replay: bad count")
    M.decode_frame(r[1]) -- validates
    for _ = 1, r[2] do
      codes[#codes + 1] = r[1]
    end
  end
  return codes
end

-- The rules profile of a replay (absent = 1), or nil and an error message
-- that names the value and the supported set.
function M.rules_of(replay)
  local profile, err = rules_mod.resolve(replay.rules)
  if not profile then
    return nil, "replay: " .. err
  end
  return profile
end

-- Structural validation. Returns true, or nil and a message. `active` (the
-- tuning, { values, ... }; default the committed tuning) supplies the bounds
-- of a rules-2 carry (max_lives, score_max).
function M.check(replay, active)
  if type(replay) ~= "table" then
    return nil, "replay: table expected"
  end
  if replay.format ~= M.FORMAT then
    return nil, "replay: unsupported format " .. tostring(replay.format)
  end
  local profile, rules_err = M.rules_of(replay)
  if not profile then
    return nil, rules_err
  end
  local stage = replay.stage ~= nil
  if not stage and replay.rules ~= nil then
    return nil, "replay: an arena replay must not carry rules (a rules profile needs a stage)"
  end
  if
    not rules_mod.has_progression(profile) and (replay.carry ~= nil or replay.item_kinds ~= nil)
  then
    return nil, "replay: carry and item_kinds belong to rules 2 and later stage replays"
  end
  local required = stage and { "name", "tuning_id" } or { "name", "arena", "tuning_id" }
  for _, k in ipairs(required) do
    if type(replay[k]) ~= "string" then
      return nil, "replay: " .. k .. " (string) required"
    end
  end
  if stage then
    if replay.arena ~= nil or replay.arena_id ~= nil then
      return nil, "replay: a stage replay has no arena or arena_id"
    end
    if not is_int(replay.stage) or replay.stage < 1 or replay.stage > 50 then
      return nil, "replay: stage must be an integer 1..50"
    end
    if replay.players ~= 1 and replay.players ~= 2 then
      return nil, "replay: players must be 1 or 2"
    end
    if not is_hex8(replay.stage_id) then
      return nil, "replay: stage_id (8 hex digits) required for a stage replay"
    end
  elseif replay.players ~= nil or replay.stage_id ~= nil then
    return nil, "replay: players and stage_id belong to stage replays"
  end
  for _, k in ipairs({ "seed", "tuning_version", "checkpoint_every" }) do
    if type(replay[k]) ~= "number" or replay[k] ~= math.floor(replay[k]) then
      return nil, "replay: " .. k .. " (integer) required"
    end
  end
  if replay.checkpoint_every < 1 then
    return nil, "replay: checkpoint_every must be >= 1"
  end
  if type(replay.debug_tuned) ~= "boolean" then
    return nil, "replay: debug_tuned (boolean) required"
  end
  local lv = replay.player_level
  if lv ~= nil and (type(lv) ~= "number" or lv ~= math.floor(lv) or lv < 0 or lv > 3) then
    return nil, "replay: player_level must be an integer 0..3"
  end
  if replay.arena_id ~= nil and not is_hex8(replay.arena_id) then
    return nil, "replay: arena_id must be 8 hex digits"
  end
  if replay.carry ~= nil then
    if lv ~= nil then
      return nil, "replay: carry and player_level are mutually exclusive"
    end
    local values = (active or tuning_mod.load()).values
    local ok, carry_err = campaign.check_carry(replay.carry, replay.players, values)
    if not ok then
      return nil, "replay: " .. carry_err
    end
  end
  if replay.item_kinds ~= nil then
    local ok, kinds_err = campaign.check_item_kinds(replay.item_kinds)
    if not ok then
      return nil, "replay: " .. kinds_err
    end
  end
  if type(replay.frames) ~= "table" or type(replay.checkpoints) ~= "table" then
    return nil, "replay: frames and checkpoints required"
  end
  local ok, err = pcall(M.expand, replay.frames)
  if not ok then
    return nil, tostring(err)
  end
  if stage and replay.players == 1 then
    for i, r in ipairs(replay.frames) do
      if r[1]:sub(4, 6) ~= "..." then
        return nil,
          ("replay %s: P2 input in a 1P stage replay (run %d, %q)"):format(replay.name, i, r[1])
      end
    end
  end
  return true
end

-- Builds the battlefield of a stage replay and checks its identity (C5).
local function resolve_stage(replay, opts)
  local ok, built = pcall(level.load_stage, replay.stage, opts and opts.resolve_stage)
  if not ok then
    return nil, ("replay %s: %s"):format(tostring(replay.name), tostring(built))
  end
  local id = level.stage_id(built, replay.players)
  if replay.stage_id ~= id then
    return nil,
      (
        "replay %s: stage_id mismatch for %s (recorded %s, loaded %s); the stage content or "
        .. "player count changed since the recording, so re-author the inputs instead of "
        .. "regenerating"
      ):format(replay.name, M.battlefield(replay), tostring(replay.stage_id), id)
  end
  return built, id
end

-- Builds the battlefield of a replay and checks its identity (G2 plan §14,
-- clarification C3). Returns the built arena and its id, or nil and an
-- error message.
function M.resolve(replay, opts)
  if M.is_stage(replay) then
    return resolve_stage(replay, opts)
  end
  local ok, built = pcall(level.load_arena, replay.arena, opts and opts.resolve_arena)
  if not ok then
    return nil, ("replay %s: %s"):format(tostring(replay.name), tostring(built))
  end
  local id = arena_mod.id(built)
  if replay.arena_id == nil then
    if not arena_mod.is_config(replay.arena) then
      return nil,
        (
          "replay %s: arena_id required for the level-format arena %s (loaded arena_id %s); "
          .. "G2 recordings and goldens must record it"
        ):format(replay.name, replay.arena, id)
    end
  elseif replay.arena_id ~= id then
    return nil,
      (
        "replay %s: arena_id mismatch for arena %s (recorded %s, loaded %s); the arena changed "
        .. "since the recording, so re-author the inputs instead of regenerating"
      ):format(replay.name, replay.arena, replay.arena_id, id)
  end
  return built, id
end

-- Runs a replay against the active tuning ({ values, version, id }).
-- Refuses a replay recorded with a different tuning id, and one whose arena
-- identity does not match (M.resolve). Asserts the tick invariants,
-- including terrain invariant 9, on every tick. opts.resolve_arena(name) ->
-- text reads level-format arenas; opts.resolve_stage(id) -> text reads
-- campaign levels (stage replays). opts.on_tick(world, tick, events) is
-- called after each step with that tick's events (presentation probes; it
-- must not mutate the world).
-- Returns { checkpoints = { { tick, hash }, ... }, final = hash, world = w }
-- or nil and an error message.
function M.run(replay, active, opts)
  opts = opts or {}
  local ok, err = M.check(replay, active)
  if not ok then
    return nil, err
  end
  -- The id is per rules profile (G5_PLAN §7.2): rules 1 hashes the G1-G4 key
  -- set only, so a legacy replay never depends on the G5 keys.
  local want_id = tuning_mod.id_for(active, M.rules_of(replay))
  if replay.tuning_id ~= want_id or replay.tuning_version ~= active.version then
    return nil,
      (
        "replay %s: tuning_id mismatch (recorded %s v%d, active %s v%d); regenerate it with "
        .. "tools/update_goldens.lua if the tuning change is intended"
      ):format(replay.name, replay.tuning_id, replay.tuning_version, want_id, active.version)
  end
  local built, arena_err = M.resolve(replay, opts)
  if not built then
    return nil, arena_err
  end
  local w = sim.new({
    arena = built,
    tuning = active.values,
    seed = replay.seed,
    player_level = replay.player_level,
    players = replay.players,
    rules = replay.rules,
    carry = replay.carry,
    item_kinds = replay.item_kinds,
  })
  local codes = M.expand(replay.frames)
  local checkpoints = {}
  local every = replay.checkpoint_every
  local prev = world_mod.copy_cells(w.cells)
  for i, code in ipairs(codes) do
    local before = w.prog and world_mod.bullet_counts(w) or nil
    local held = rules_mod.has_stun(w.rules) and stun.snapshot(w) or nil
    sim.step(w, M.decode_frame(code))
    local events = w.events:drain()
    local bad = sim.violations(w)
    for _, p in ipairs(stun.hold_violations(w, held, events)) do
      bad[#bad + 1] = p -- invariant 14b (rules 3)
    end
    if before then -- rules 2: invariant 4b needs the tick's shots (F1)
      for _, p in ipairs(world_mod.bullet_rise_violations(w, before, events)) do
        bad[#bad + 1] = p
      end
    end
    for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, events)) do
      bad[#bad + 1] = p
    end
    for j = 1, #prev do
      prev[j] = w.cells[j]
    end
    if #bad > 0 then
      return nil,
        ("replay %s: invariant violated at tick %d: %s"):format(
          replay.name,
          w.tick,
          table.concat(bad, "; ")
        )
    end
    if opts.on_tick then
      opts.on_tick(w, w.tick, events)
    end
    if i % every == 0 or i == #codes then
      checkpoints[#checkpoints + 1] = { w.tick, sim.hash(w) }
    end
  end
  return { checkpoints = checkpoints, final = sim.hash(w), world = w }
end

-- Runs the replay and compares its checkpoints with the recorded ones.
-- Returns true, or nil and the first difference.
function M.verify(replay, active, opts)
  local result, err = M.run(replay, active, opts)
  if not result then
    return nil, err
  end
  local want = replay.checkpoints
  if #want ~= #result.checkpoints then
    return nil,
      ("replay %s: %d checkpoints recorded, %d computed"):format(
        replay.name,
        #want,
        #result.checkpoints
      )
  end
  for i, cp in ipairs(result.checkpoints) do
    if want[i][1] ~= cp[1] or want[i][2] ~= cp[2] then
      return nil,
        ("replay %s: checkpoint %d differs at tick %d (recorded %s, computed %s)"):format(
          replay.name,
          i,
          cp[1],
          tostring(want[i][2]),
          cp[2]
        )
    end
  end
  return true
end

-- A new recording for live play (src/app). Tagged debug_tuned when the
-- tuning was modified with the F5 overlay. New recordings always carry the
-- arena identity and the players' level (clarifications C2, C3); stage
-- recordings carry stage, players and stage_id instead (G4 C5). G5 stage
-- recordings add rules, the entry carry and item_kinds when present
-- (independent copies; legacy recordings are unchanged).
local function copy_plain(v)
  if type(v) ~= "table" then
    return v
  end
  local out = {}
  for k, x in pairs(v) do
    out[k] = copy_plain(x)
  end
  return out
end

function M.new_recording(meta)
  local where = meta.stage and ("stage %02d (%dP)"):format(meta.stage, meta.players)
    or ("the " .. tostring(meta.arena) .. " arena")
  return {
    format = M.FORMAT,
    name = meta.name,
    description = meta.description or ("recorded in " .. where),
    arena = meta.arena,
    arena_id = meta.arena_id,
    stage = meta.stage,
    players = meta.players,
    stage_id = meta.stage_id,
    rules = meta.rules,
    carry = copy_plain(meta.carry),
    item_kinds = copy_plain(meta.item_kinds),
    player_level = meta.player_level,
    seed = meta.seed,
    tuning_id = meta.tuning_id,
    tuning_version = meta.tuning_version,
    debug_tuned = meta.debug_tuned == true,
    checkpoint_every = meta.checkpoint_every or 60,
    frames = {},
    checkpoints = {},
  }
end

-- Appends one tick (its InputFrame and the resulting world) to a recording.
function M.record(rec, frame, w)
  local code = M.encode_frame(frame)
  local last = rec.frames[#rec.frames]
  if last and last[1] == code then
    last[2] = last[2] + 1
  else
    rec.frames[#rec.frames + 1] = { code, 1 }
  end
  if w.tick % rec.checkpoint_every == 0 then
    rec.checkpoints[#rec.checkpoints + 1] = { w.tick, sim.hash(w) }
  end
end

-- An independent, complete copy of a recording at world w's current tick:
-- the frames and checkpoints so far, plus a final checkpoint when the tick
-- is not on the checkpoint grid. The live recording is never modified, so
-- play can continue and be saved again (G1 review P2-1).
function M.snapshot(rec, w)
  local copy = M.new_recording(rec)
  for i, r in ipairs(rec.frames) do
    copy.frames[i] = { r[1], r[2] }
  end
  for i, cp in ipairs(rec.checkpoints) do
    copy.checkpoints[i] = { cp[1], cp[2] }
  end
  local last = copy.checkpoints[#copy.checkpoints]
  if w.tick > 0 and (not last or last[1] ~= w.tick) then
    copy.checkpoints[#copy.checkpoints + 1] = { w.tick, sim.hash(w) }
  end
  return copy
end

return M
