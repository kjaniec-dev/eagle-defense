-- luacheck: ignore 631
-- Generates the InputFrames of the three G6 golden stage replays (G6_PLAN
-- §6.5, owner clarification C4). One-off authoring aid, kept for provenance.
-- It writes the three rules-3 fixtures with empty checkpoints; then run
--   luajit tools/update_goldens.lua tests/fixtures/replays/stage01_g6_friendly_fire.lua \
--     tests/fixtures/replays/stage02_g6_stun_hostile.lua \
--     tests/fixtures/replays/stage01_g6_solo.lua
-- to compute them. The 14 frozen goldens are never touched: this tool writes
-- only the three names below and refuses to overwrite a fixture that is not a
-- rules-3 file.
--   luajit tools/gen_g6_replay_inputs.lua [--verbose]
-- It never searches differently, so the same tree gives the same files.
--
-- Every frame is a pure function of the world (no RNG, clock or presentation
-- input). The generator tries campaign seeds 1, 2, ... (the stage seed is
-- campaign.stage_seed(seed, stage), as a live session) until the run meets
-- the golden's predicate, asserts it and prints what really happened.
--
--   stage01_g6_friendly_fire  stage 01, 2P, fresh session, a scripted exchange:
--                      P1 shoots P2 while its spawn shield stands (blocked), then
--                      stuns it; P2 holds direction and fire through the stun
--                      (ignored); a second hit refreshes the stun; after it
--                      expires both fire at once (a mutual stun). No life, score
--                      or level changes.
--   stage02_g6_stun_hostile   stage 02, 2P, entered from a carry (lives 2/3,
--                      levels 1/0): the bots fight and P1 shoots P2 whenever it
--                      is in line, until a stunned P2 is destroyed by an enemy
--                      bullet (stun cleared, life lost, respawn unstunned and
--                      shielded) while P1 keeps playing.
--   stage01_g6_solo           stage 01, 1P, rules 3: the bot clears the stage;
--                      P2 input is neutral; no stun is possible.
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
local terrain = require("src.sim.terrain")
local world_mod = require("src.sim.world")
local stun = require("src.sim.stun")

local ACTIVE = tuning.load()
local D = ACTIVE.values.stun_ticks
local TAIL = 60
local LIMIT = 9000
local MAX_SEEDS = 400
local T = units.TANK
local HALF = math.floor(T / 2)

local M = {}

local function player(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

local function has_bullet(w, id)
  for _, b in ipairs(w.bullets) do
    if b.alive and b.owner == id then
      return true
    end
  end
  return false
end

local function blank()
  return { dir = nil, fire = false, fire_pressed = false }
end

local function press(dir)
  return { dir = dir, fire = true, fire_pressed = true }
end

-- ---------------------------------------------------------------------------
-- stage01_g6_friendly_fire: the scripted exchange (a state machine over the
-- world and the census, never over wall-clock or randomness)
-- ---------------------------------------------------------------------------
local OFFSETS = { 0 }

local function new_script(offset)
  return { phase = "approach", offset = offset }
end

-- Stage 01: both spawns are on rows 24-25 (x 8-9 and 16-17 tiles); the corridor
-- between them is closed by the HQ walls, so both drive up three tiles to
-- rows 21-22, where the row is open and a brick row stops them on one line.
local function scripted_frame(st, w, census)
  local p1, p2 = player(w, 1), player(w, 2)
  local f = { blank(), blank() }
  local phase = st.phase
  local b1, b2 = has_bullet(w, p1.id), has_bullet(w, p2.id)
  if phase == "approach" then
    f[1].dir, f[2].dir = "up", "up"
    if p1.y == st.last_y1 and p2.y == st.last_y2 and p1.y == p2.y then
      st.still = (st.still or 0) + 1
    else
      st.still = 0
    end
    st.last_y1, st.last_y2 = p1.y, p2.y
    if st.still >= 3 then
      st.phase = "turn"
    end
  elseif phase == "turn" then
    f[1].dir = "right" -- P1 turns toward P2 (P2 is still shielded)
    st.phase = "shoot_shield"
  elseif phase == "shoot_shield" then
    f[1] = press(nil)
    st.phase = "wait_shield"
  elseif phase == "wait_shield" then
    -- the shot met P2's spawn shield (blocked); wait until it is gone
    if p2.shield == 0 and not b1 then
      f[1] = press(nil)
      st.phase = "stun"
    end
  elseif phase == "stun" then
    if census.stuns >= 1 and p2.stun > 0 and p2.stun <= D - 40 and not b1 then
      f[1] = press(nil) -- a second hit while the first stun still runs
      st.phase = "refresh"
    end
  elseif phase == "refresh" then
    if census.refreshes >= 1 then
      st.phase = "wait_free"
    end
  elseif phase == "wait_free" then
    if p2.stun == 0 and not b1 and not b2 then
      st.phase = "close"
    end
  elseif phase == "close" then
    -- drive together until the boxes touch, then both fire in the same tick
    f[1].dir, f[2].dir = "right", "left"
    if p1.x == st.last_x1 and p2.x == st.last_x2 and p2.x - p1.x <= T then
      st.still = (st.still or 0) + 1
    else
      st.still = 0
    end
    st.last_x1, st.last_x2 = p1.x, p2.x
    if st.still >= 2 then
      st.phase = "mutual"
    end
  elseif phase == "mutual" then
    f[1] = press(nil)
    f[2] = press(nil)
    st.phase = "after"
  elseif phase == "after" then
    if p1.stun == 0 and p2.stun == 0 and census.mutual then
      st.free_since = st.free_since or w.tick
      if w.tick - st.free_since >= 90 then
        st.phase = "done"
      end
    else
      st.free_since = nil
    end
  end
  -- a stunned player holds its direction and fire: the simulation ignores them
  if p1.stun > 0 then
    f[1] = press("right")
  end
  if p2.stun > 0 then
    f[2] = press("left")
  end
  return f
end

-- ---------------------------------------------------------------------------
-- stage02_g6_stun_hostile: the bots, plus P1 shooting P2 whenever it is in line
-- ---------------------------------------------------------------------------
local BLOCKS = terrain.BLOCKS_TANKS

local function centre(t)
  return t.x + HALF, t.y + HALF
end

-- The direction from `me` to `other` when it is in line and the corridor
-- between them is free of anything that blocks a tank or a bullet.
local function line_to(w, me, other)
  local mx, my = centre(me)
  local ox, oy = centre(other)
  local dx, dy = ox - mx, oy - my
  local x, y, wd, ht, dir
  if math.abs(dx) < bot.ALIGN then
    dir = dy < 0 and "up" or "down"
    x, y, wd, ht = me.x, math.min(me.y, other.y) + T, T, math.max(0, math.abs(other.y - me.y) - T)
  elseif math.abs(dy) < bot.ALIGN then
    dir = dx < 0 and "left" or "right"
    x, y, wd, ht = math.min(me.x, other.x) + T, me.y, math.max(0, math.abs(other.x - me.x) - T), T
  else
    return nil
  end
  if wd > 0 and ht > 0 and terrain.box_hits(w.cells, x, y, wd, ht, BLOCKS) then
    return nil
  end
  return dir, math.abs(dx) + math.abs(dy)
end

local GRIEF_STUNS = 6 -- P1 stops griefing after this many stuns

local function grief_frame(c, w, census)
  local frame = bot.frame(c.bot, w)
  local p1, p2 = player(w, 1), player(w, 2)
  if
    p1
    and p2
    and p1.present
    and p2.present
    and p2.shield == 0
    and p2.stun == 0
    and p1.stun == 0
    and census.stuns < GRIEF_STUNS
  then
    local dir, dist = line_to(w, p1, p2)
    if dir and dist <= 12 * T then
      if p1.facing ~= dir then
        frame[1] = { dir = dir, fire = false, fire_pressed = false }
      else
        local fire = not has_bullet(w, p1.id)
        frame[1] = { dir = nil, fire = fire, fire_pressed = fire }
      end
    end
  end
  return frame
end

-- ---------------------------------------------------------------------------
-- the common run loop
-- ---------------------------------------------------------------------------
local function new_census()
  return {
    stuns = 0,
    refreshes = 0,
    shield_blocked = 0,
    mutual = false,
    life_lost = {},
    eliminated = 0,
    respawns = 0,
    held_stunned_ticks = 0,
    dead_while_stunned = nil,
    respawn_clean = false,
    p1_shots_after = 0,
    stun_events = 0,
  }
end

local function play(spec, seed, carry, offset)
  local built = level.load_stage(spec.stage, levels.read_stage)
  local w = sim.new({
    arena = built,
    tuning = ACTIVE.values,
    seed = seed,
    players = spec.players,
    rules = 3,
    carry = carry,
  })
  local c = { bot = bot.new({ collect = true }), script = spec.script and new_script(offset) }
  local codes = {}
  local census = new_census()
  local tail, end_at
  local prev = world_mod.copy_cells(w.cells)
  while true do
    local frame
    if spec.kind == "scripted" then
      frame = scripted_frame(c.script, w, census)
    elseif spec.kind == "grief" then
      frame = grief_frame(c, w, census)
    else
      frame = bot.frame(c.bot, w)
    end
    if w.players == 1 then
      frame[2] = blank()
    end
    codes[#codes + 1] = replay.encode_frame(frame)
    local before = world_mod.bullet_counts(w)
    local snap = stun.snapshot(w)
    local stunned_before = {}
    for _, t in ipairs(w.tanks) do
      if t.kind == "player" and t.stun > 0 then
        stunned_before[t.slot] = true
        if t.slot == 2 and frame[2].dir and frame[2].fire then
          census.held_stunned_ticks = census.held_stunned_ticks + 1
        end
      end
    end
    sim.step(w, frame)
    local events = w.events:drain()
    local bad = sim.violations(w)
    for _, p in ipairs(world_mod.bullet_rise_violations(w, before, events)) do
      bad[#bad + 1] = p
    end
    for _, p in ipairs(stun.hold_violations(w, snap, events)) do
      bad[#bad + 1] = p
    end
    for _, p in ipairs(world_mod.terrain_violations(prev, w.cells, events)) do
      bad[#bad + 1] = p
    end
    for i = 1, #prev do
      prev[i] = w.cells[i]
    end
    assert(#bad == 0, spec.name .. ": " .. table.concat(bad, "; "))
    local stuns_this_tick = 0
    for _, e in ipairs(events) do
      if e.type == "player_stunned" then
        census.stuns = census.stuns + 1
        stuns_this_tick = stuns_this_tick + 1
        if e.refreshed then
          census.refreshes = census.refreshes + 1
        end
      elseif e.type == "tank_hit" and e.friendly and e.shielded and e.tank <= 2 then
        census.shield_blocked = census.shield_blocked + 1
      elseif e.type == "player_life_lost" then
        census.life_lost[e.slot] = (census.life_lost[e.slot] or 0) + 1
        if stunned_before[e.slot] and not census.dead_while_stunned then
          census.dead_while_stunned = e.slot
        end
      elseif e.type == "player_eliminated" then
        census.eliminated = census.eliminated + 1
      elseif e.type == "tank_respawn" then
        census.respawns = census.respawns + 1
        local t = player(w, e.tank)
        if census.dead_while_stunned == e.tank and t.stun == 0 and e.shield == 180 then
          census.respawn_clean = true
          end_at = end_at or (w.tick + 240)
        end
      elseif e.type == "shot" and e.tank == 1 and census.respawn_clean then
        census.p1_shots_after = census.p1_shots_after + 1
      end
    end
    if stuns_this_tick >= 2 then
      census.mutual = true
    end
    if w.outcome and not tail then
      tail = TAIL
    elseif tail then
      tail = tail - 1
    end
    local done = tail == 0
      or w.tick >= (spec.limit or LIMIT)
      or (spec.kind == "scripted" and c.script.phase == "done")
      or (end_at and w.tick >= end_at)
    if done then
      break
    end
  end
  return { codes = codes, world = w, census = census, built = built, script = c.script }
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
    name = "stage01_g6_friendly_fire",
    stage = 1,
    players = 2,
    kind = "scripted",
    script = true,
    description = "G6 golden (rules 3): stage 01 in 2P from a fresh session; a scripted "
      .. "friendly-fire exchange: P1's shot meets P2's spawn shield (no stun), then stuns P2; "
      .. "P2 holds direction and fire through the stun (ignored); a second hit refreshes it; "
      .. "after it expires both fire at once (a mutual stun). Lives, score and level never change.",
    accept = function(r)
      local w, c = r.world, r.census
      local p1, p2 = w.prog.players[1], w.prog.players[2]
      return r.script.phase == "done"
        and c.shield_blocked >= 1
        and c.stuns >= 4
        and c.refreshes >= 1
        and c.mutual
        and c.held_stunned_ticks >= D
        and total(c.life_lost) == 0
        and p1.lives == w.tuning.start_lives
        and p2.lives == w.tuning.start_lives
        and p1.score == 0
        and p2.score == 0
        and player(w, 1).level == 0
        and player(w, 2).level == 0
        and w.outcome == nil
    end,
  },
  {
    name = "stage02_g6_stun_hostile",
    stage = 2,
    players = 2,
    kind = "grief",
    description = "G6 golden (rules 3): stage 02 in 2P entered from a carry (P1: 2 lives, level "
      .. "1; P2: 3 lives, level 0); the scripted defence plays and P1 shoots P2 whenever it is in "
      .. "line, until a stunned P2 is destroyed by an enemy bullet: the stun is cleared, a life is "
      .. "lost, the respawn is unstunned and shielded, and P1 keeps playing.",
    accept = function(r)
      local w, c = r.world, r.census
      return c.dead_while_stunned == 2
        and c.respawn_clean
        and c.p1_shots_after >= 1
        and not w.prog.players[1].out
        and c.stuns >= 1
        and w.outcome == nil
    end,
  },
  {
    name = "stage01_g6_solo",
    stage = 1,
    players = 1,
    kind = "bot",
    limit = 1800,
    description = "G6 golden (rules 3): stage 01 in 1P from a fresh session, 1800 ticks of the "
      .. "scripted defence; P2 input is neutral and no stun is possible. The same inputs under "
      .. "rules 2 give the same run.",
    accept = function(r)
      return r.census.stuns == 0 and player(r.world, 2) == nil and r.world.outcome == nil
    end,
  },
}

local CARRY = {
  {
    lives = 2,
    score = 1200,
    level = 1,
    kills = { 8, 3, 1, 0 },
    pickups = 1,
  },
  {
    lives = 3,
    score = 900,
    level = 0,
    kills = { 6, 2, 0, 0 },
    pickups = 0,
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

local function search(spec, carry, verbose)
  local offsets = spec.script and OFFSETS or { 0 }
  for cs = 1, MAX_SEEDS do
    local seed = campaign.stage_seed(cs, spec.stage)
    for _, off in ipairs(offsets) do
      local r = play(spec, seed, carry, off)
      if verbose then
        print(
          ("  %s campaign seed %d offset %d: %s at tick %d, stuns %d refresh %d mutual %s dead-stunned %s"):format(
            spec.name,
            cs,
            off,
            tostring(r.world.outcome),
            r.world.tick,
            r.census.stuns,
            r.census.refreshes,
            tostring(r.census.mutual),
            tostring(r.census.dead_while_stunned)
          )
        )
      end
      if spec.accept(r) then
        return r, cs, seed, off
      end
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
    rules = 3,
    carry = carry,
    tuning_id = tuning.id_for(ACTIVE, 3),
    tuning_version = ACTIVE.version,
  })
  recording.frames = replay.compress(r.codes)
  local path = ("tests/fixtures/replays/%s.lua"):format(spec.name)
  -- never overwrite anything but a rules-3 file of ours
  local old = io.open(path, "rb")
  if old then
    local existing = serialize.decode(old:read("*a"))
    old:close()
    assert(
      type(existing) == "table" and existing.rules == 3,
      path .. " exists and is not a rules-3 fixture; refusing to overwrite"
    )
  end
  local f = assert(frozen.open_write(path))
  f:write(serialize.encode(recording))
  f:close()
end

local function report(spec, r, cs, seed, off)
  local w, c = r.world, r.census
  print(
    ("gen_g6: %s campaign seed %d (stage seed %d, offset %d): %s at tick %d, %d ticks, %d runs"):format(
      spec.name,
      cs,
      seed,
      off,
      tostring(w.outcome),
      w.tick,
      #r.codes,
      #replay.compress(r.codes)
    )
  )
  print(
    ("gen_g6:   stuns %d (refreshed %d, shield-blocked friendly hits %d, mutual %s), held-through-stun ticks %d, lives lost %d, dead while stunned: %s"):format(
      c.stuns,
      c.refreshes,
      c.shield_blocked,
      tostring(c.mutual),
      c.held_stunned_ticks,
      total(c.life_lost),
      tostring(c.dead_while_stunned)
    )
  )
end

function M.main(argv)
  local verbose = argv[1] == "--verbose"
  for _, spec in ipairs(SPECS) do
    local carry = spec.name == "stage02_g6_stun_hostile" and CARRY or nil
    local r, cs, seed, off = search(spec, carry, verbose)
    write(spec, r, seed, carry)
    report(spec, r, cs, seed, off)
  end
  assert(find_spec("stage01_g6_solo"))
end

if arg and arg[0] and arg[0]:match("gen_g6_replay_inputs%.lua$") then
  M.main(arg)
end

return M
