-- The compact live recording behind F8 (src/app/session_recorder.lua; R3
-- review P2-1 follow-up): it must save exactly what replay.record +
-- replay.snapshot save, on every golden replay, and keep its retained
-- memory far inside the C7 budget over a 10-minute stress session.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local recorder = require("src.app.session_recorder")
local perf = require("src.app.perf")
local table_new = require("table.new")

local DIR = "tests/fixtures/replays/"
local NAMES = {
  "movement_tour",
  "shooting_gallery",
  "cancellation_duel",
  "stress_run",
  "terrain_tour",
  "brick_demolition",
  "steel_and_power",
  "terrain_stress",
  "g3_showcase",
}
local ACTIVE = tuning.load()

local function meta(r)
  return {
    name = "arena",
    arena = r.arena,
    arena_id = r.arena_id,
    player_level = r.player_level,
    seed = r.seed,
    tuning_id = r.tuning_id,
    tuning_version = r.tuning_version,
    debug_tuned = false,
  }
end

describe("session recorder: F8 saves exactly what replay.record saves", function()
  for _, name in ipairs(NAMES) do
    for _, chunk in ipairs({ recorder.CHUNK, 3 }) do
      it(("%s (chunk %d)"):format(name, chunk), function()
        local r = assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
        local codes = replay.expand(r.frames)
        local ref = replay.new_recording(meta(r))
        local saved_chunk = recorder.CHUNK
        recorder.CHUNK = chunk
        local rec = recorder.new(meta(r))
        local compared = 0
        local ok, err = pcall(function()
          assert(replay.run(r, ACTIVE, {
            resolve_arena = levels.read_arena,
            on_tick = function(w, tick)
              local frame = replay.decode_frame(codes[tick])
              replay.record(ref, frame, w)
              recorder.record(rec, frame, w)
              if tick % 97 == 0 or tick == #codes then
                local a = serialize.encode(replay.snapshot(ref, w))
                local b = serialize.encode(recorder.snapshot(rec, w))
                assert(a == b, ("%s: snapshot differs at tick %d"):format(name, tick))
                compared = compared + 1
              end
            end,
          }))
        end)
        recorder.CHUNK = saved_chunk
        assert(ok, err)
        assert.is_true(compared >= 2)
        assert.are.same(ref, recorder.full(rec)) -- the live table too
        -- the full recording verifies as a replay
        local final = recorder.full(rec)
        assert.are.equal(#codes, #replay.expand(final.frames))
      end)
    end
  end

  it("packs runs longer than one varint byte and many distinct codes", function()
    local r = recorder.new({ arena = "g1_arena", seed = 1, checkpoint_every = 1000000 })
    local ref = replay.new_recording({ arena = "g1_arena", seed = 1, checkpoint_every = 1000000 })
    local dirs = { "up", "down", "left", "right", false }
    local w = { tick = 0 }
    local function step(frame)
      w.tick = w.tick + 1
      recorder.record(r, frame, w)
      replay.record(ref, frame, w)
    end
    for _ = 1, 20000 do -- one run of 20000 ticks: a 3-byte varint
      step({ { dir = "up" }, {} })
    end
    for i = 1, 2000 do -- every code, short runs
      local d1, d2 = dirs[i % 5 + 1], dirs[math.floor(i / 5) % 5 + 1]
      step({
        { dir = d1 or nil, fire = i % 2 == 0, fire_pressed = i % 3 == 0 },
        { dir = d2 or nil, fire = i % 7 < 3, fire_pressed = i % 4 == 0 },
      })
    end
    assert.are.same(ref.frames, recorder.full(r).frames)
    assert.is_true(#r.codes > 100)
  end)
end)

describe("session recorder: retained memory (real collectgarbage)", function()
  -- Two measurements of the same sessions (F-01, G3-native-macos.md §7).
  --
  -- Interpreter (exact): no compiled code, so the growth between the two
  -- controlled GCs is exactly the Lua data retained. Every retention bound
  -- is asserted here.
  --
  -- JIT on, as in the game: collectgarbage("count") also counts LuaJIT's
  -- compiler memory, which differs between identical runs. Compiled traces
  -- (hundreds of KiB in a fresh sandbox process; the native 46.6 KiB of the
  -- ae1c0da gate is consistent with them, but its trace memory was not
  -- measured) are freed before each count; the compiler's grow-only buffers
  -- are not (steps of 8 or 16 KiB, at most 19 KiB in 300 sandbox runs). The
  -- original JIT assertions keep their original bounds on top of that.
  --
  -- Every controlled GC collects until the count is stable: one cycle only
  -- halves an oversized string table, so after the string-heavy specs
  -- before this one two cycles leave up to 2 KiB of shrinking for the next
  -- count, which would hide that much retained growth.
  local function controlled_gc()
    jit.flush()
    local count
    for _ = 1, 64 do
      local last = count
      collectgarbage("collect")
      count = collectgarbage("count")
      if count == last then
        return
      end
    end
    error(("heap did not settle after 64 full collections: %.3f KiB"):format(count))
  end

  -- A real g3_showcase world driven by the perf stress script for `ticks`
  -- ticks after a warm-up; `rec(frame, w, k)` runs after each measured
  -- tick k. Returns the Lua heap growth in KiB between two controlled GCs,
  -- and the world (alive at the second count).
  local function session(ticks, rec)
    local w = sim.new({
      arena = level.load_arena("g3_showcase", levels.read_arena),
      tuning = ACTIVE.values,
      seed = 1,
    })
    for _ = 1, 600 do
      sim.step(w, perf.stress_frame(w.tick + 1))
      w.events:drain()
    end
    controlled_gc()
    local before = collectgarbage("count")
    for k = 1, ticks do
      local frame = perf.stress_frame(w.tick + 1)
      sim.step(w, frame)
      w.events:drain()
      if rec then
        rec(frame, w, k)
      end
    end
    controlled_gc()
    return collectgarbage("count") - before, w
  end

  -- `session` with the JIT off
  local function interpreted(ticks, rec)
    jit.flush()
    jit.off()
    local ok, growth, w = pcall(session, ticks, rec)
    jit.on()
    assert(ok, growth)
    return growth, w
  end

  -- world only, with the compact recorder, with replay.record
  local function three(measure, ticks)
    local base = measure(ticks)
    local r = recorder.new({ arena = "g3_showcase", seed = 1 })
    local compact = measure(ticks, function(frame, w)
      recorder.record(r, frame, w)
    end)
    local ref = replay.new_recording({ arena = "g3_showcase", seed = 1 })
    local plain = measure(ticks, function(frame, w)
      replay.record(ref, frame, w)
    end)
    assert.are.equal(ticks, r.ticks)
    assert.are.same(ref.frames, recorder.full(r).frames)
    assert.are.same(ref.checkpoints, recorder.full(r).checkpoints)
    return base, compact, plain
  end

  -- the original bounds, on either measurement
  local function check(base, compact, plain, how)
    -- the world itself does not grow (control for the two measurements)
    assert.is_true(math.abs(base) < 32, ("world alone grew %.3f KiB (%s)"):format(base, how))
    -- the plain replay tables are the growth the perf capture found
    assert.is_true(
      plain - base > 4 * perf.HEAP_GROWTH_MAX_KIB,
      ("replay.record grew %.1f KiB (%s)"):format(plain - base, how)
    )
    -- the compact recording keeps every tick in a fraction of the budget
    -- (about 1 byte per tick under this script)
    assert.is_true(
      compact - base < perf.HEAP_GROWTH_MAX_KIB / 2,
      ("session recorder grew %.1f KiB (%s)"):format(compact - base, how)
    )
  end

  -- `rec` that keeps `kib` KiB of array slots on the world at tick 1800
  local function world_leak(kib)
    return function(_, w, k)
      if k == 1800 then
        local keep = table_new(kib * 128, 0)
        for i = 1, kib * 128 do
          keep[i] = i
        end
        w.test_leak = keep
      end
    end
  end

  -- a 600 s session at 60 Hz, and twice that
  for _, ticks in ipairs({ 36000, 72000 }) do
    it(
      ("%d ticks of stress input: the compact recording stays far inside 256 KiB"):format(ticks),
      function()
        local base, compact, plain = three(interpreted, ticks)
        check(base, compact, plain, "interpreter")
        -- exact: the world retains nothing at all
        assert.is_true(math.abs(base) < 1, ("world alone grew %.3f KiB (interpreter)"):format(base))
        local jbase, jcompact, jplain = three(session, ticks)
        check(jbase, jcompact, jplain, "JIT")
      end
    )
  end

  it("positive control: retained world data fails the world-only control", function()
    -- 40 KiB kept on the world, less than the 46.6 KiB of F-01
    local kib = 40
    local exact, w1 = interpreted(36000, world_leak(kib))
    assert.is_true(
      exact > kib - 1 and exact < kib + 1,
      ("%d KiB kept, measured %.3f KiB (interpreter)"):format(kib, exact)
    )
    assert.is_false(math.abs(exact) < 32)
    local jitted, w2 = session(36000, world_leak(kib))
    assert.is_false(
      math.abs(jitted) < 32,
      ("%d KiB kept, measured %.3f KiB (JIT)"):format(kib, jitted)
    )
    assert.are.equal(kib * 128, #w1.test_leak)
    assert.are.equal(kib * 128, #w2.test_leak)
  end)
end)

describe("session recorder: G5 header fields (rules, carry, item_kinds)", function()
  local STAGE_ACTIVE = tuning.load()

  local function stage_meta(extra)
    local built = level.load_stage(1, levels.read_stage)
    local m = {
      name = "stage",
      stage = 1,
      players = 2,
      stage_id = level.stage_id(built, 2),
      seed = 1,
      tuning_id = STAGE_ACTIVE.ids[2],
      tuning_version = STAGE_ACTIVE.version,
      debug_tuned = false,
      rules = 2,
      carry = {
        { lives = 2, score = 3400, level = 1, kills = { 12, 4, 1, 0 }, pickups = 2 },
        { lives = 0, score = 2100, level = 0, kills = { 8, 3, 1, 0 }, pickups = 1 },
      },
      item_kinds = { "helmet", "shovel" },
    }
    for k, v in pairs(extra or {}) do
      m[k] = v
    end
    return m
  end

  it("saves exactly what replay.record saves, header fields included, and replays", function()
    local meta2 = stage_meta()
    local w = sim.new({
      arena = level.load_stage(1, levels.read_stage),
      tuning = STAGE_ACTIVE.values,
      seed = 1,
      players = 2,
      rules = 2,
      carry = meta2.carry,
      item_kinds = meta2.item_kinds,
    })
    local ref, rec = replay.new_recording(meta2), recorder.new(meta2)
    for i = 1, 130 do
      local frame = { { dir = i % 50 < 25 and "left" or "right", fire_pressed = i % 20 == 0 }, {} }
      sim.step(w, frame)
      replay.record(ref, frame, w)
      recorder.record(rec, frame, w)
    end
    local a, b = replay.snapshot(ref, w), recorder.snapshot(rec, w)
    assert.are.equal(serialize.encode(a), serialize.encode(b))
    assert.are.equal(2, b.rules)
    assert.are.same(meta2.carry, b.carry)
    assert.are.same({ "helmet", "shovel" }, b.item_kinds)
    assert.is_true(replay.verify(b, STAGE_ACTIVE, { resolve_stage = levels.read_stage }))
  end)

  it("a legacy recording carries none of them, so legacy outputs do not change", function()
    local legacy = stage_meta({ rules = false, carry = false, item_kinds = false })
    legacy.rules, legacy.carry, legacy.item_kinds = nil, nil, nil
    legacy.tuning_id = STAGE_ACTIVE.ids[1]
    local snap = recorder.snapshot(recorder.new(legacy), { tick = 0 })
    assert.is_nil(snap.rules)
    assert.is_nil(snap.carry)
    assert.is_nil(snap.item_kinds)
    assert.is_nil(serialize.encode(snap):find("rules", 1, true))
  end)
end)
