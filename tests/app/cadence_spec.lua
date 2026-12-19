-- Refresh-rate independence (owner decision 2026-12-09, G4_PLAN §19): the
-- game must play identically whatever rate it is rendered at. These
-- scenarios drive the REAL fixed-step loop (src/core/loop.lua) and the
-- REAL app state (sim + presentation, src/app/states/arena.lua) with
-- synthetic rendering cadences, from fixed 60, 75, 100, 120, 144, 165 and
-- 240 Hz to a slow 30 Hz machine, random jitter, a variable-refresh glide
-- and stalls, and assert observable outcomes:
--   * the committed goldens (stage01_win 2P victory, stage02_loss 1P
--     defeat, the G3 showcase arena) reproduce every recorded checkpoint
--     and the same state hash on EVERY tick at every cadence, with the
--     same outcome and the same presentation state;
--   * at 60 Hz and above a rendered frame never runs more than one tick
--     (no doubled steps), and no simulation time is dropped;
--   * time accounting: ticks x step + dropped + accumulator is exactly the
--     (clamped) rendered time, so the game is only ever delayed by a stall,
--     never sped up, and a stall's backlog is gone after one frame;
--   * the real App.frame path with keyboard events through the real
--     devices/mapper gives the same InputFrame on every tick at every
--     cadence, and a tap shorter than one tick at 240 Hz is not lost;
--   * every frame drawn while the simulation did not advance draws exactly
--     what the frame before it drew, and a tick draws the same at 60, 144
--     and 240 Hz and under jitter (tests/render/gfx_stub.lua).

local audio = require("src.audio")
local null_audio = require("src.audio.backend_null")
local sha256 = require("tools.lib.sha256")
local serialize = require("src.core.serialize")
local hash = require("src.core.hash")
local loop_mod = require("src.core.loop")
local rng_mod = require("src.core.rng")
local statemachine = require("src.core.statemachine")
local replay = require("src.sim.replay")
local sim = require("src.sim.sim")
local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local arena_state = require("src.app.states.arena")
local mapper_mod = require("src.input.mapper")
local devices_mod = require("src.input.devices")
local bindings = require("config.bindings")
local gfx_stub = require("tests.render.gfx_stub")
local arena_view = require("src.render.arena_view")
local rules_mod = require("src.sim.rules")

local STEP = 1 / 60

local function load_fixture(name)
  return assert(serialize.decode(assert(fs.read("tests/fixtures/replays/" .. name .. ".lua"))))
end

-- The app state a golden runs in, wired as the app wires it (the render
-- check opens a stage golden's stage and players, an arena golden's arena).
local function new_state(r, sound)
  local ctx = {
    audio = sound,
    stage = r.stage,
    players = r.players,
    rules = r.stage and (r.rules or 1) or nil,
    -- a rules-2 or rules-3 golden starts from its recorded entry state, as the
    -- render check wires it (src/app/app.lua)
    entry = rules_mod.has_progression(r.rules)
        and { carry = r.carry, item_kinds = r.item_kinds, seed = r.seed }
      or nil,
    arena = r.arena,
    player_level = r.player_level,
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

-- Presentation state digest (effects, particles, track phases, HUD stats,
-- HQ decor): all derived per tick, never from the frame rate.
local function pres_digest(st)
  local p = st.pres
  return hash.string(serialize.encode({
    fx = p.fx,
    anim = p.anim,
    stats = p.stats,
    owner = p.owner,
    hq = p.hq or false,
    counts = st.counts,
  }))
end

-- Cadences: functions returning the next frame's duration (seconds).
local function fixed(hz)
  return function()
    return 1 / hz
  end
end

-- Random frame times from 2 to 40 ms (25 to 500 FPS), project RNG.
local function jitter(seed)
  local r = rng_mod.new(seed)
  return function()
    return r:range(2000, 40000) / 1e6
  end
end

-- A variable-refresh glide: the rate sweeps 48 -> 144 -> 48 Hz every 400
-- frames (VRR / ProMotion-like).
local function glide()
  local i = 0
  return function()
    i = i + 1
    local phase = (i % 400) / 400
    local tri = phase < 0.5 and phase * 2 or (1 - phase) * 2
    return 1 / (48 + 96 * tri)
  end
end

-- 144 Hz with a stall every 150 frames, cycling through 40, 70, 84, 100
-- and 250 ms and 2 s (the loop clamps a frame to 0.25 s).
local STALLS = { 0.040, 0.070, 0.084, 0.100, 0.250, 2.0 }
local function stalls()
  local i = 0
  return function()
    i = i + 1
    if i % 150 == 0 then
      return STALLS[(i / 150 - 1) % #STALLS + 1]
    end
    return 1 / 144
  end
end

-- Plays a golden through the real loop at a cadence. Returns the state
-- hash of every tick and the loop's accounting.
local function play(r, cadence, disabled)
  local codes = replay.expand(r.frames)
  local cue_log = {}
  local sound = audio.new({
    audio = not disabled,
    backend_factory = null_audio.new,
    request = function(cue)
      cue_log[#cue_log + 1] = ("%d %s %d %.9f %.9f %d"):format(
        cue.tick,
        cue.cue,
        cue.variant,
        cue.pan,
        cue.gain_db,
        cue.key
      )
    end,
  })
  local st = new_state(r, sound)
  local loop = loop_mod.new()
  local hashes, stuns = {}, {}
  local out = { frames = 0, max_ran = 0, idle = 0, rendered = 0, after_stall = 0 }
  local prev_dt = 0
  while loop.tick < #codes do
    out.frames = out.frames + 1
    assert(out.frames < 20 * #codes, "the loop stopped advancing")
    local dt = cadence()
    out.rendered = out.rendered + math.min(dt, loop.max_frame_dt)
    local ran = loop:advance(dt, function(tick)
      if tick <= #codes then
        st:tick(replay.decode_frame(codes[tick]))
        hashes[tick] = sim.hash(st.world)
        local a, b = st.world.tanks[1], st.world.tanks[2]
        stuns[tick] = (a and a.stun or 0) * 1000 + (b and b.stun or 0)
      end
    end)
    out.max_ran = math.max(out.max_ran, ran)
    if ran == 0 then
      out.idle = out.idle + 1
    end
    if prev_dt > 0.035 then
      -- the frame after a stall: its backlog was caught up (or dropped)
      out.after_stall = math.max(out.after_stall, ran)
    end
    prev_dt = dt
  end
  out.hashes = hashes
  out.stuns = stuns
  out.loop = loop
  out.world = st.world
  out.pres = pres_digest(st)
  out.ticks = #codes
  out.cue_log = table.concat(cue_log, "\n") .. "\n"
  sound.quit()
  return out
end

local function first_difference(a, b, n)
  for t = 1, n do
    if a[t] ~= b[t] then
      return t
    end
  end
  return nil
end

local GOLDENS = {
  { name = "stage01_win", outcome = "victory" },
  { name = "stage02_loss", outcome = "defeat" },
  { name = "g3_showcase" },
  -- G6 (rules 3): a friendly stun and its 180-tick boundaries, and a stage-02
  -- golden entered from a recorded carry (the entry state is reconstructed)
  {
    name = "stage01_g6_friendly_fire",
    stun = true,
    audio_digest = "ef948c1379a59ecba5fcb478a5ac40e2f524531e45d33d8d094019e9d76fcb8e",
  },
  {
    name = "stage02_g6_stun_hostile",
    stun = true,
    carry = true,
    audio_digest = "27f8df9cadecc0d59a326acd347a2ae9fced181a315b8970c9ef953ed077946d",
  },
  { name = "stage13_g7_countryside" },
  { name = "stage28_g7_industrial" },
  { name = "stage32_g7_winter" },
  { name = "stage47_g7_stronghold" },
}

-- { label, make = a fresh cadence (generators are stateful), kind }
local function steady(hz)
  return {
    ("%d Hz"):format(hz),
    function()
      return fixed(hz)
    end,
    hz = hz,
  }
end
local CADENCES = {
  steady(60),
  steady(75),
  steady(100),
  steady(120),
  steady(144),
  steady(165),
  steady(240),
  steady(30), -- a slow machine: two ticks per frame
  {
    "jitter 2-40 ms",
    function()
      return jitter(7)
    end,
    irregular = true,
  },
  { "variable refresh 48-144 Hz", glide, irregular = true },
  { "144 Hz with stalls up to 2 s", stalls, stalls = true },
}

describe("refresh-rate independence: goldens at every rendering cadence", function()
  for _, g in ipairs(GOLDENS) do
    describe(g.name, function()
      local r = load_fixture(g.name)
      -- the reference: one tick per frame, exactly as the goldens were made
      local ref = play(r, fixed(60))

      it("the 60 Hz reference reproduces the committed golden", function()
        for _, cp in ipairs(r.checkpoints) do
          assert.are.equal(cp[2], ref.hashes[cp[1]], ("checkpoint at tick %d"):format(cp[1]))
        end
        if g.outcome then
          assert.are.equal(g.outcome, ref.world.outcome)
        end
      end)

      if g.audio_digest then
        it(
          "pins the ordered cue-request digest and preserves results with audio disabled",
          function()
            assert.are.equal(g.audio_digest, sha256.hex(ref.cue_log))
            local disabled = play(r, fixed(60), true)
            assert.are.equal(ref.cue_log, disabled.cue_log)
            assert.are.same(ref.hashes, disabled.hashes)
          end
        )
      end

      if g.stun then
        it("the reference really stuns, for exactly 180 ticks per uninterrupted stun", function()
          local runs, prev = 0, nil
          local D = require("src.sim.tuning").load().values.stun_ticks
          for t = 1, ref.ticks do
            local v = ref.stuns[t]
            for _, n in ipairs({ math.floor(v / 1000), v % 1000 }) do
              assert.is_true(n >= 0 and n <= D, "stun out of bounds at tick " .. t)
            end
            if v > 0 and (prev or 0) == 0 then
              runs = runs + 1
            end
            prev = v
          end
          assert.is_true(runs >= 2, "the golden has at least two stuns")
          local peak = 0
          for t = 1, ref.ticks do
            peak = math.max(peak, math.floor(ref.stuns[t] / 1000), ref.stuns[t] % 1000)
          end
          assert.are.equal(D, peak)
        end)
      end

      for _, c in ipairs(CADENCES) do
        it(("plays identically at %s"):format(c[1]), function()
          local got = play(r, c[2]())
          local t = first_difference(ref.hashes, got.hashes, got.ticks)
          assert.is_nil(
            t,
            t and ("tick %d differs: %s vs %s"):format(t, ref.hashes[t], tostring(got.hashes[t]))
          )
          for _, cp in ipairs(r.checkpoints) do
            assert.are.equal(cp[2], got.hashes[cp[1]])
          end
          assert.are.equal(ref.world.outcome, got.world.outcome)
          assert.are.equal(ref.pres, got.pres)
          assert.are.equal(ref.cue_log, got.cue_log)
          if g.stun then
            -- the stun counters (so every stun start and end) tick by tick
            for k = 1, got.ticks do
              assert.are.equal(ref.stuns[k], got.stuns[k], "stun counters at tick " .. k)
            end
          end

          -- accounting: the game is delayed by dropped time, never sped up
          local lp = got.loop
          local accounted = lp.tick * STEP + lp.dropped + lp.accumulator
          assert.is_true(
            math.abs(accounted - got.rendered) < 1e-6,
            ("ticks x step + dropped + accumulator %.9f ~= rendered %.9f"):format(
              accounted,
              got.rendered
            )
          )
          if c.hz then
            -- steady cadences: never a dropped tick, and at 60 Hz and above
            -- one tick per frame at most (a 30 Hz frame runs two)
            assert.are.equal(0, lp.dropped)
            assert.are.equal(c.hz >= 60 and 1 or 2, got.max_ran)
            if c.hz > 60 then
              -- the frames that ran no tick only redrew the same state
              assert.are.equal(got.frames - lp.tick, got.idle)
            end
          elseif c.irregular then
            -- frames up to 40 ms: caught up in full, nothing dropped
            assert.are.equal(0, lp.dropped)
          else
            -- stalls: only those beyond the catch-up limit (5 ticks,
            -- 83.3 ms) drop time; the next frame runs at most one tick
            assert.is_true(lp.dropped > 0)
            assert.is_true(got.after_stall <= 1, "a stall's backlog leaked into the next frame")
            assert.are.equal(lp.max_steps, got.max_ran)
          end
        end)
      end
    end)
  end
end)

describe("refresh-rate independence: stall recovery", function()
  it("catches up a stall within the limit in one frame, without dropping time", function()
    -- 70 ms = 4.2 ticks: four ticks in the stalled frame, then 1 per frame
    local loop = loop_mod.new()
    for _ = 1, 10 do
      loop:advance(1 / 120, function() end)
    end
    local ran = loop:advance(0.070, function() end)
    assert.is_true(ran == 4 or ran == 5)
    assert.are.equal(0, loop.dropped)
    for _ = 1, 30 do
      assert.is_true(loop:advance(1 / 120, function() end) <= 1)
    end
    local total = 10 / 120 + 0.070 + 30 / 120
    assert.is_true(math.abs(loop.tick * STEP + loop.accumulator - total) < 1e-9)
  end)

  it("drops only the part of a stall beyond the catch-up limit, then runs normally", function()
    local loop = loop_mod.new()
    loop:advance(0.101, function() end) -- 6.06 ticks of time: 5 run
    assert.are.equal(5, loop.tick)
    assert.is_true(math.abs(loop.dropped - (0.101 - 5 * STEP)) < 1e-9)
    assert.are.equal(0, loop.accumulator)
    -- recovery: the next frames tick at the display rate, no burst
    local ticks = 0
    for _ = 1, 144 do
      ticks = ticks + loop:advance(1 / 144, function() end)
    end
    assert.is_true(ticks == 59 or ticks == 60)
  end)
end)

-- The real App.frame path (src/app/app.lua): keyboard events through the
-- real devices and mapper, sampled once per tick, at several cadences.
describe("refresh-rate independence: the real App.frame input path", function()
  local App = require("src.app.app")

  -- Keyboard script by tick: events delivered between the frame that ran
  -- tick t-1 and the one that runs tick t. Above 60 Hz the frames between
  -- two ticks run none, and the events are spread one per such frame, so
  -- a tap (press + release) can land entirely between two ticks.
  local SCRIPT = {
    [5] = { { "press", "d" } },
    [12] = { { "press", "space" }, { "release", "space" } }, -- P1 tap
    [20] = { { "press", "left" } },
    [26] = { { "press", "rctrl" }, { "release", "rctrl" } }, -- P2 tap
    [40] = { { "release", "d" }, { "press", "w" } },
    [55] = { { "press", "space" } },
    [70] = { { "release", "space" }, { "press", "a" }, { "release", "w" } },
    [90] = { { "release", "left" }, { "press", "space" }, { "release", "space" } },
    [110] = { { "release", "a" } },
  }
  local TICKS = 150

  local function run(hz)
    local saved = {}
    for _, k in ipairs({ "opts", "automated", "loop", "mapper", "devices", "stats", "machine" }) do
      saved[k] = App[k]
    end
    local previous = rawget(_G, "love")
    local now, held = 0, {}
    rawset(_G, "love", {
      timer = {
        getTime = function()
          return now
        end,
      },
      keyboard = {
        isDown = function(k)
          return held[k] == true
        end,
      },
      joystick = {
        getJoysticks = function()
          return {}
        end,
      },
      event = { push = function() end },
    })
    local ok, result = pcall(function()
      local ctx = {
        stage = 1,
        players = 2,
        rules = 1, -- the legacy stage-01 smoke pin
        read_level = levels.read_arena,
        read_stage = levels.read_stage,
        quit = function() end,
        save_replay = function()
          return "mem"
        end,
      }
      local st = arena_state.new(ctx)
      local frames, hashes = {}, {}
      local tick_fn = st.tick
      st.tick = function(self, frame)
        tick_fn(self, frame)
        frames[#frames + 1] = replay.encode_frame(frame)
        hashes[#hashes + 1] = sim.hash(self.world)
      end
      App.opts = {}
      App.automated = nil
      App.loop = loop_mod.new()
      App.mapper = mapper_mod.new(bindings)
      App.devices = devices_mod.new(bindings)
      App.stats = { sim_ms = 0, ticks_last = 0, frame_ms = 0 }
      App.machine = statemachine.new({ states = { arena = st }, transitions = {} })
      App.machine:start("arena")
      local dt = 1 / hz
      local pending, pending_tick = {}, 0
      local n = 0
      while App.loop.tick < TICKS do
        n = n + 1
        assert(n < 10 * TICKS * hz / 60)
        local next_tick = App.loop.tick + 1
        if pending_tick ~= next_tick then
          pending_tick = next_tick
          pending = {}
          for i, e in ipairs(SCRIPT[next_tick] or {}) do
            pending[i] = e
          end
        end
        -- will this frame run the next tick? then deliver the rest now
        local ticks_now = App.loop.accumulator + dt + 1e-9 >= App.loop.step
        while #pending > 0 do
          local e = table.remove(pending, 1)
          if e[1] == "press" then
            held[e[2]] = true
            App.keypressed(e[2], e[2], false)
          else
            held[e[2]] = nil
            App.keyreleased(e[2])
          end
          if not ticks_now then
            break -- one event per frame between two ticks
          end
        end
        now = now + dt
        App.frame(dt)
      end
      return { frames = frames, hashes = hashes, shots = st.pres.stats }
    end)
    rawset(_G, "love", previous)
    for k, v in pairs(saved) do
      App[k] = v
    end
    assert(ok, result)
    return result
  end

  it("gives the same InputFrame and state on every tick at 60 to 240 Hz", function()
    local ref = run(60)
    assert.are.equal(TICKS, #ref.frames)
    -- the taps registered: P1 fire pressed on tick 12, P2 on tick 26
    assert.truthy(ref.frames[12]:sub(1, 3):find("P", 1, true))
    assert.truthy(ref.frames[26]:sub(4, 6):find("P", 1, true))
    for _, hz in ipairs({ 75, 100, 120, 144, 165, 240 }) do
      local got = run(hz)
      assert.are.same(ref.frames, got.frames, hz .. " Hz InputFrames")
      assert.are.same(ref.hashes, got.hashes, hz .. " Hz state hashes")
      assert.are.same(ref.shots, got.shots, hz .. " Hz shots")
    end
  end)

  it("a tap that starts and ends between two ticks at 240 Hz is not lost", function()
    local got = run(240)
    -- tick 12: press and release arrived in two different frames, neither
    -- of which ran a tick; the mapper latched the press for tick 12
    assert.are.equal("P", got.frames[12]:sub(3, 3))
    assert.is_true(got.shots[1].shots >= 1)
  end)
end)

-- Rendering: a frame that runs no tick draws the same thing as the frame
-- before it, and a tick is drawn the same at any cadence.
describe("refresh-rate independence: what a frame draws", function()
  local stub, restore

  before_each(function()
    stub, restore = gfx_stub.install()
  end)

  after_each(function()
    restore()
  end)

  -- A digest of the logged draw calls: call names and their arguments
  -- (numbers, strings, booleans; textures and quads by their identity),
  -- colour, blend mode and target. Draws into the terrain cache and its
  -- canopy are left out: the first draw after a tick that changed terrain
  -- updates the cache (its dirty cells) and later redraws reuse it, so
  -- only what is drawn from the cache onwards is the frame.
  local function draw_digest()
    local cache = {}
    for _, c in ipairs(arena_view.internal_canvases()) do
      if c[1] == "terrain" or c[1] == "canopy" then
        cache[c[2]] = true
      end
    end
    local parts = {}
    local function arg_text(a)
      local ty = type(a)
      if ty == "number" then
        return ("%.4f"):format(a)
      elseif ty == "table" then
        local id = tostring(a.type) .. ":" .. tostring(a.path or a.name or a.w)
        if a.x and a.w then
          id = id .. ("@%s,%s,%s,%s"):format(a.x, a.y, a.w, a.h)
        end
        return id
      end
      return tostring(a)
    end
    for _, c in ipairs(stub.calls) do
      if not cache[c.canvas] then
        parts[#parts + 1] = c.name
        parts[#parts + 1] = table.concat(c.color, ",")
        parts[#parts + 1] = tostring(c.blend)
        parts[#parts + 1] = c.canvas and ("%sx%s"):format(c.canvas.w, c.canvas.h) or "screen"
        for i = 1, c.n or #c.args do
          parts[#parts + 1] = arg_text(c.args[i])
        end
      end
    end
    return hash.string(table.concat(parts, "|"))
  end

  local FROM, TO = 300, 316 -- stage01_win: enemies on the field, shots, terrain

  local function draws(cadence)
    arena_view.reset()
    local r = load_fixture("stage01_win")
    local codes = replay.expand(r.frames)
    local st = new_state(r)
    local loop = loop_mod.new()
    local by_tick, repeats = {}, 0
    while loop.tick < TO do
      loop:advance(cadence(), function(tick)
        st:tick(replay.decode_frame(codes[tick]))
      end)
      if loop.tick >= FROM and loop.tick <= TO then
        stub.clear()
        st:draw()
        local d = draw_digest()
        if by_tick[loop.tick] then
          -- a redraw of the same tick (no tick ran): identical
          assert.are.equal(by_tick[loop.tick], d, "redraw of tick " .. loop.tick)
          repeats = repeats + 1
        end
        by_tick[loop.tick] = d
      end
    end
    return by_tick, repeats
  end

  it("draws every tick identically at 60, 144 and 240 Hz and under jitter", function()
    local ref, ref_repeats = draws(fixed(60))
    assert.are.equal(0, ref_repeats)
    for _, c in ipairs({ { "144 Hz", fixed(144) }, { "240 Hz", fixed(240) } }) do
      local got, repeats = draws(c[2])
      assert.is_true(repeats > 0, c[1] .. ": some frames ran no tick")
      for t = FROM, TO do
        assert.are.equal(ref[t], got[t], c[1] .. " tick " .. t)
      end
    end
    -- jitter: frames of several ticks skip drawing some ticks; every tick
    -- that is drawn is drawn as at 60 Hz
    local got = draws(jitter(3))
    local n = 0
    for t, d in pairs(got) do
      assert.are.equal(ref[t], d, "jitter tick " .. t)
      n = n + 1
    end
    assert.is_true(n >= 5)
  end)

  -- G5 (WP6b): the rules-2 presentation (carrier flash, shield ring, Clock
  -- tint, power-up pulse, grenade flash, shovel warning, HUD bars) derives
  -- every phase from the sim tick, so a tick draws the same at any cadence.
  it("draws a rules-2 world identically per tick at 60, 144 and 240 Hz and under jitter", function()
    local G = require("tests.render.g5_helpers")
    local presentation = require("src.render.presentation")
    local powerups = require("src.sim.powerups")
    local terrain_plan = require("src.render.terrain_plan")
    local FROM2, TO2 = 20, 60

    local function g5_draws(cadence)
      arena_view.reset()
      local w, built = G.world({ players = 2 })
      powerups.place(w, "star", 7 * 256, 7 * 256)
      G.enemy(w, "basic", 8 * 256, 3 * 256, { carrier = true })
      G.enemy(w, "power", 3 * 256, 3 * 256)
      w.prog.clock = 200
      w.prog.shovel.left = 150
      for i = 1, 8 do
        w.prog.shovel.blocks[i] = "steel"
        for _, idx in ipairs(terrain_plan.block_cells(i)) do
          w.cells[idx] = require("src.sim.terrain").CODE.steel
        end
      end
      local st = G.state(w, { built = built })
      local loop = loop_mod.new()
      local by_tick, repeats = {}, 0
      while loop.tick < TO2 do
        loop:advance(cadence(), function(tick)
          sim.step(w, nil)
          local events = w.events:drain()
          if tick == 25 then
            events[#events + 1] = {
              type = "tank_destroyed",
              tank = 99,
              archetype = "basic",
              x = 100,
              y = 100,
              by_kind = "powerup",
              by_slot = 1,
              cause = "grenade",
            }
          end
          presentation.update(st.pres, events, w)
        end)
        if loop.tick >= FROM2 and loop.tick <= TO2 then
          stub.clear()
          arena_view.draw(st)
          local d = draw_digest()
          if by_tick[loop.tick] then
            assert.are.equal(by_tick[loop.tick], d, "redraw of tick " .. loop.tick)
            repeats = repeats + 1
          end
          by_tick[loop.tick] = d
        end
      end
      return by_tick, repeats
    end

    local ref, ref_repeats = g5_draws(fixed(60))
    assert.are.equal(0, ref_repeats)
    for _, c in ipairs({ { "144 Hz", fixed(144) }, { "240 Hz", fixed(240) } }) do
      local got, repeats = g5_draws(c[2])
      assert.is_true(repeats > 0, c[1] .. ": some frames ran no tick")
      for t = FROM2, TO2 do
        assert.are.equal(ref[t], got[t], c[1] .. " tick " .. t)
      end
    end
    local got = g5_draws(jitter(3))
    local n = 0
    for t, d in pairs(got) do
      assert.are.equal(ref[t], d, "jitter tick " .. t)
      n = n + 1
    end
    assert.is_true(n >= 5)
  end)
end)

describe("G8 render motion at fixed, variable and stalled frame rates", function()
  it("preserves hashes, drained events, RNG state and F8 recordings with motion enabled", function()
    local recording = load_fixture("stage01_g6_friendly_fire")
    local code = replay.expand(recording.frames)
    local presentation = require("src.render.presentation")
    local interpolation = require("src.render.interpolation")
    local layout = require("src.render.layout")
    local recorder = require("src.app.session_recorder")
    local size = require("config.presentation").TILE_PX

    local function run(cadence, smooth)
      local events, hashes = {}, {}
      local st = arena_state.new({
        stage = recording.stage,
        players = recording.players,
        rules = 3,
        read_stage = levels.read_stage,
        entry = {
          carry = recording.carry,
          seed = recording.seed,
          item_kinds = recording.item_kinds,
        },
        post = { bloom = smooth },
        flash = smooth and "off" or "full",
        present_extra = function(_, batch, board)
          events[#events + 1] = serialize.encode(batch)
          return batch, board
        end,
      })
      st:enter()
      presentation.motion(st.pres, st.world, smooth)
      st.pres.shake_enabled = smooth
      local loop, cutoff = loop_mod.new(), math.min(540, #code)
      while loop.tick < cutoff do
        loop:advance(cadence(), function(tick)
          if tick <= cutoff then
            st:tick(replay.decode_frame(code[tick]))
            hashes[#hashes + 1] = sim.hash(st.world)
          end
        end)
        if smooth then
          local view = layout.build(st.world, size)
          interpolation.place(st.pres.motion, view.tanks, st.world.cells, loop:alpha(), size, 0, 0)
        end
      end
      return { hashes, events, st.world.rng:get_state(), recorder.snapshot(st.recording, st.world) }
    end

    local baseline = run(fixed(60), false)
    for _, cadence in ipairs({ fixed(60), fixed(144), fixed(240), jitter(813), stalls() }) do
      assert.are.same(baseline, run(cadence, true))
    end
  end)
end)
