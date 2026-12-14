-- Generates the InputFrames of the G5 golden stage replays (G5_PLAN §10,
-- WP7a). One-off authoring aid, kept for provenance. It writes the three
-- rules-2 fixtures with empty checkpoints; then run
--   luajit tools/update_goldens.lua tests/fixtures/replays/stage01_g5_clear.lua \
--     tests/fixtures/replays/stage02_g5_defeat.lua tests/fixtures/replays/stage02_g5_carry.lua
-- to compute them. Existing legacy (rules 1) goldens are never touched: this
-- tool writes only the three names below and refuses to overwrite a fixture
-- that is not a rules-2 file.
--   luajit tools/gen_g5_replay_inputs.lua [--verbose]
-- Running it again rewrites the three G5 fixtures (rules 2 may still change
-- inside the G5 PR, with a call-out); it never searches differently, so the
-- same tree gives the same files.
--
-- The players follow the deterministic stage bot (src/app/stage_bot.lua)
-- with two additions, both pure functions of the world (no RNG, clock or
-- presentation input): (1) a power-up chase: a player that has no enemy in
-- its line of fire steers toward the uncollected power-up when it is the
-- nearest present player and the power-up is within CHASE_RANGE, (2) a
-- scripted "charge": from a tick on, a player drives at the nearest enemy
-- without firing until it has lost the requested number of lives (a death
-- and respawn, or elimination). The generator tries campaign seeds 1, 2, ...
-- (the stage seed is campaign.stage_seed(seed, stage), as a live session)
-- until the run meets the golden's predicate, asserts it, and prints the
-- coverage it really achieved (which power-ups were collected, etc.); the
-- six power-ups themselves are proved by scenario tests, not by golden luck.
--
--   stage01_g5_clear  stage 01, 2P, fresh session: P2 charges the enemy once
--                     (a death and respawn), carrier drops are collected, the
--                     roster is cleared (victory)
--   stage02_g5_defeat stage 02, 1P, fresh session: after a while the player
--                     charges until the lives run out: players_out defeat
--                     with the HQ standing
--   stage02_g5_carry  stage 02, 2P, entered with the carry_out that
--                     campaign.finish_stage derives from the finished world
--                     of stage01_g5_clear (the chain), and a forced drop script
--                     (item_kinds); the bot does not clear it (players_out)
package.path = "./?.lua;" .. package.path
local frozen = require("tools.lib.frozen")
local replay = require("src.sim.replay")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local bot = require("src.app.stage_bot")
local campaign = require("src.sim.campaign")
local units = require("src.sim.units")
local world_mod = require("src.sim.world")

local ACTIVE = tuning.load()
local TAIL = 60
local LIMIT = 18000
local MAX_SEEDS = 400
local CHASE_RANGE = 8 * units.TILE
local T = units.TANK
local HALF = math.floor(T / 2)

local M = {}

local function centre(t)
  return t.x + HALF, t.y + HALF
end

-- An enemy within the bot's alignment band of the player (its line of fire).
local function enemy_in_line(w, me)
  local mx, my = centre(me)
  for _, e in ipairs(w.tanks) do
    if e.kind == "enemy" and e.present then
      local ex, ey = centre(e)
      if math.abs(ex - mx) < bot.ALIGN or math.abs(ey - my) < bot.ALIGN then
        return true
      end
    end
  end
  return false
end

local function nearest_enemy(w, me)
  local best, bd
  for _, e in ipairs(w.tanks) do
    if e.kind == "enemy" and e.present then
      local d = math.abs(e.x - me.x) + math.abs(e.y - me.y)
      if not bd or d < bd then
        best, bd = e, d
      end
    end
  end
  return best
end

-- Direction from tank t toward the point (x, y): the larger axis, the other
-- one for a while when the tank did not move for four ticks.
local function steer(st, t, x, y)
  if st.last_x == t.x and st.last_y == t.y then
    st.stuck = st.stuck + 1
  else
    st.stuck = 0
  end
  st.last_x, st.last_y = t.x, t.y
  if st.stuck >= 4 then
    st.flip, st.stuck = 30, 0
  end
  local dx, dy = x - t.x, y - t.y
  local horizontal = math.abs(dx) >= math.abs(dy)
  if math.abs(dx) < 16 then
    horizontal = false
  elseif math.abs(dy) < 16 then
    horizontal = true
  end
  if st.flip > 0 then
    st.flip = st.flip - 1
    horizontal = not horizontal
  end
  if horizontal then
    return dx < 0 and "left" or "right"
  end
  return dy < 0 and "up" or "down"
end

-- One player controller per run: the bot, the chase and the scripted charge.
local function new_controller(spec)
  local c = { bot = bot.new(), chase = {}, charge = {}, spec = spec }
  for slot = 1, 2 do
    c.chase[slot] = { stuck = 0, flip = 0 }
    c.charge[slot] = { stuck = 0, flip = 0 }
  end
  return c
end

local function frame_for(c, w)
  local frame = bot.frame(c.bot, w)
  local u = w.prog.powerup
  local script = c.spec.charge
  for _, me in ipairs(w.tanks) do
    if me.kind == "player" and me.present then
      local slot = me.slot
      local p = w.prog.players[slot]
      -- the scripted charge: from `from` on, until the player has lost `lives`
      local ch = script and script[slot]
      if ch and w.tick >= ch.from and p.lives > ch.until_lives then
        local e = nearest_enemy(w, me)
        local dir = e and steer(c.charge[slot], me, e.x, e.y) or nil
        frame[slot] = { dir = dir, fire = false, fire_pressed = false }
      elseif u and not enemy_in_line(w, me) then
        -- chase: the nearest present player goes for the power-up
        local mine = math.abs(u.x - me.x) + math.abs(u.y - me.y)
        local nearest = true
        for _, o in ipairs(w.tanks) do
          if o ~= me and o.kind == "player" and o.present then
            local d = math.abs(u.x - o.x) + math.abs(u.y - o.y)
            if d < mine or (d == mine and o.slot < slot) then
              nearest = false
            end
          end
        end
        if nearest and mine <= CHASE_RANGE then
          local dir = steer(c.chase[slot], me, u.x, u.y)
          frame[slot] = { dir = dir, fire = false, fire_pressed = false }
        end
      end
    end
  end
  if w.players == 1 then
    frame[2] = { dir = nil, fire = false, fire_pressed = false }
  end
  return frame
end

-- Plays one stage until its outcome plus TAIL frozen ticks (or LIMIT). Returns
-- { codes, world, census } where census counts what really happened.
local function play(spec, seed, carry)
  local built = level.load_stage(spec.stage, levels.read_stage)
  local w = sim.new({
    arena = built,
    tuning = ACTIVE.values,
    seed = seed,
    players = spec.players,
    rules = 2,
    carry = carry,
    item_kinds = spec.item_kinds,
  })
  local c = new_controller(spec)
  local codes = {}
  local census = { pickups = {}, drops = 0, life_lost = {}, eliminated = 0, respawns = 0 }
  local tail
  local prev = world_mod.copy_cells(w.cells)
  while true do
    local frame = frame_for(c, w)
    codes[#codes + 1] = replay.encode_frame(frame)
    local before = world_mod.bullet_counts(w)
    sim.step(w, frame)
    local events = w.events:drain()
    local bad = sim.violations(w)
    for _, p in ipairs(world_mod.bullet_rise_violations(w, before, events)) do
      bad[#bad + 1] = p
    end
    for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, events)) do
      bad[#bad + 1] = p
    end
    for i = 1, #prev do
      prev[i] = w.cells[i]
    end
    assert(#bad == 0, spec.name .. ": " .. table.concat(bad, "; "))
    for _, e in ipairs(events) do
      if e.type == "powerup_taken" then
        census.pickups[e.kind] = (census.pickups[e.kind] or 0) + 1
      elseif e.type == "powerup_spawned" then
        census.drops = census.drops + 1
      elseif e.type == "player_life_lost" then
        census.life_lost[e.slot] = (census.life_lost[e.slot] or 0) + 1
      elseif e.type == "player_eliminated" then
        census.eliminated = census.eliminated + 1
      elseif e.type == "tank_respawn" then
        census.respawns = census.respawns + 1
      end
    end
    if w.outcome and not tail then
      tail = TAIL
    elseif tail then
      tail = tail - 1
    end
    if tail == 0 or w.tick >= LIMIT then
      break
    end
  end
  return { codes = codes, world = w, census = census, built = built }
end

local function pickups_text(census)
  local parts = {}
  for _, kind in ipairs({ "star", "grenade", "helmet", "clock", "shovel", "tank" }) do
    if census.pickups[kind] then
      parts[#parts + 1] = kind .. "=" .. census.pickups[kind]
    end
  end
  return #parts > 0 and table.concat(parts, " ") or "none"
end

local function total(t)
  local n = 0
  for _, v in pairs(t) do
    n = n + v
  end
  return n
end

local SPECS = {
  {
    name = "stage01_g5_clear",
    stage = 1,
    players = 2,
    charge = { [2] = { from = 900, until_lives = 2 } }, -- P2 loses one of its 3 lives
    description = "G5 golden (rules 2): stage 01 in 2P from a fresh session; P2 charges the "
      .. "enemy once (a death and a respawn), carrier drops are collected (one of them a Star "
      .. "that is kept to the end), the 20-enemy roster is cleared, then 60 frozen ticks after "
      .. "stage_clear",
    accept = function(r)
      local w, c = r.world, r.census
      -- the carry must hold an upgrade (a Star kept to the end), so the chain
      -- golden proves that the level is carried
      local carried_level = false
      if w.outcome == "victory" then
        local out = campaign.finish_stage(w).carry_out
        carried_level = out[1].level > 0 or out[2].level > 0
      end
      return w.outcome == "victory"
        and carried_level
        and (c.life_lost[2] or 0) == 1
        and c.respawns >= 1
        and c.drops >= 2
        and total(c.pickups) >= 2
    end,
  },
  {
    name = "stage02_g5_defeat",
    stage = 2,
    players = 1,
    charge = { [1] = { from = 1200, until_lives = 0 } }, -- until every life is gone
    description = "G5 golden (rules 2): stage 02 in 1P from a fresh session; after a while the "
      .. "player charges the enemy until its three lives are gone: players_out defeat with the "
      .. "HQ standing, then 60 frozen ticks after game_over",
    accept = function(r)
      local w = r.world
      return w.outcome == "defeat" and w.hq.alive and w.prog.players[1].out
    end,
  },
  {
    name = "stage02_g5_carry",
    stage = 2,
    players = 2,
    item_kinds = { "shovel", "star", "helmet" }, -- the first three drops are scripted
    description = "G5 golden (rules 2): stage 02 in 2P entered with the carry derived by "
      .. "campaign.finish_stage from the finished world of stage01_g5_clear (lives, scores, "
      .. "upgrades, kills, pickups) and a scripted drop order (Shovel, Star, Helmet); the "
      .. "scripted defence plays on to its outcome (it does not clear this stage with the "
      .. "carry), then 60 frozen ticks",
    accept = function(r)
      local c = r.census
      return total(c.pickups) >= 1 and r.world.outcome == "defeat"
    end,
  },
}

local function find_spec(name)
  for _, s in ipairs(SPECS) do
    if s.name == name then
      return s
    end
  end
  error("no spec " .. name)
end

-- Tries campaign seeds 1, 2, ... until the spec's predicate holds.
local function search(spec, carry, verbose)
  for cs = 1, MAX_SEEDS do
    local seed = campaign.stage_seed(cs, spec.stage)
    local r = play(spec, seed, carry)
    local w = r.world
    if verbose then
      print(
        ("  %s campaign seed %d: %s at tick %s, pickups %s, drops %d, lost %d, elim %d"):format(
          spec.name,
          cs,
          tostring(w.outcome),
          tostring(w.outcome_tick),
          pickups_text(r.census),
          r.census.drops,
          total(r.census.life_lost),
          r.census.eliminated
        )
      )
    end
    if spec.accept(r) then
      return r, cs, seed
    end
  end
  error(("%s: no campaign seed 1..%d met the golden's predicate"):format(spec.name, MAX_SEEDS))
end

local function write(spec, r, seed, carry)
  local recording = replay.new_recording({
    name = spec.name,
    description = spec.description,
    stage = spec.stage,
    players = spec.players,
    stage_id = level.stage_id(r.built, spec.players),
    seed = seed,
    rules = 2,
    carry = carry,
    item_kinds = spec.item_kinds,
    tuning_id = tuning.id_for(ACTIVE, 2),
    tuning_version = ACTIVE.version,
  })
  recording.frames = replay.compress(r.codes)
  local path = ("tests/fixtures/replays/%s.lua"):format(spec.name)
  -- never overwrite a legacy fixture: only rules-2 files of ours may be rewritten
  local old = io.open(path, "rb")
  if old then
    local existing = serialize.decode(old:read("*a"))
    old:close()
    assert(
      type(existing) == "table" and existing.rules == 2,
      path .. " exists and is not a rules-2 golden; refusing to overwrite"
    )
  end
  local f = assert(frozen.open_write(path))
  f:write(serialize.encode(recording))
  f:close()
end

local function report(spec, r, cs, seed)
  local w, c = r.world, r.census
  local reason = w.outcome == "defeat" and (w.hq.alive and "players_out" or "hq_destroyed") or ""
  print(
    ("gen_g5: %s campaign seed %d (stage seed %d): %s %s at tick %s, %d ticks, %d runs"):format(
      spec.name,
      cs,
      seed,
      tostring(w.outcome),
      reason,
      tostring(w.outcome_tick),
      #r.codes,
      #replay.compress(r.codes)
    )
  )
  print(
    ("gen_g5:   pickups %s; drops %d; lives lost %s; eliminated %d; respawns %d"):format(
      pickups_text(c),
      c.drops,
      total(c.life_lost) == 0 and "none"
        or ("P1 %d P2 %d"):format(c.life_lost[1] or 0, c.life_lost[2] or 0),
      c.eliminated,
      c.respawns
    )
  )
end

function M.main(argv)
  local verbose = argv[1] == "--verbose"
  local clear = find_spec("stage01_g5_clear")
  local defeat = find_spec("stage02_g5_defeat")
  local carry_spec = find_spec("stage02_g5_carry")

  -- the chain: stage 02 starts from the carry the finished world of stage 01
  -- yields (campaign.finish_stage), under the same campaign seed; the first
  -- campaign seed whose stage 01 meets its golden's predicate and whose
  -- stage 02 (entered with that carry) meets the carry golden's is used
  local r1, r3, cs1, seed1, seed3, carry
  for cs = 1, MAX_SEEDS do
    local seed = campaign.stage_seed(cs, clear.stage)
    local r = play(clear, seed, nil)
    if verbose then
      print(
        ("  %s campaign seed %d: %s at tick %s, pickups %s"):format(
          clear.name,
          cs,
          tostring(r.world.outcome),
          tostring(r.world.outcome_tick),
          pickups_text(r.census)
        )
      )
    end
    if clear.accept(r) then
      local result = campaign.finish_stage(r.world)
      assert(result.outcome == "victory", "the chain needs the victory of stage 01")
      local entry = result.carry_out
      local seed2 = campaign.stage_seed(cs, carry_spec.stage)
      local second = play(carry_spec, seed2, entry)
      if verbose then
        print(
          ("  %s campaign seed %d: %s at tick %s, pickups %s"):format(
            carry_spec.name,
            cs,
            tostring(second.world.outcome),
            tostring(second.world.outcome_tick),
            pickups_text(second.census)
          )
        )
      end
      if carry_spec.accept(second) then
        r1, r3, cs1, seed1, seed3, carry = r, second, cs, seed, seed2, entry
        break
      end
    end
  end
  assert(r1, "no campaign seed gave a chain meeting both goldens' predicates")
  write(clear, r1, seed1, nil)
  report(clear, r1, cs1, seed1)

  local r2, cs2, seed2 = search(defeat, nil, verbose)
  write(defeat, r2, seed2, nil)
  report(defeat, r2, cs2, seed2)

  write(carry_spec, r3, seed3, carry)
  report(carry_spec, r3, cs1, seed3)
  for slot = 1, 2 do
    local c = carry[slot]
    print(
      ("gen_g5:   carry P%d: lives %d score %d level %d kills %s pickups %d"):format(
        slot,
        c.lives,
        c.score,
        c.level,
        table.concat(c.kills, "/"),
        c.pickups
      )
    )
  end
end

if arg and arg[0] and arg[0]:match("gen_g5_replay_inputs%.lua$") then
  M.main(arg)
end

return M
