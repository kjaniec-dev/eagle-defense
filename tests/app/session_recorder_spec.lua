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
  -- A real g3_showcase world driven by the perf stress script for `ticks`
  -- ticks after a warm-up; `rec(frame, w)` records each tick. Returns the
  -- Lua heap growth in KiB between two controlled GCs.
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
    collectgarbage("collect")
    collectgarbage("collect")
    local before = collectgarbage("count")
    for _ = 1, ticks do
      local frame = perf.stress_frame(w.tick + 1)
      sim.step(w, frame)
      w.events:drain()
      if rec then
        rec(frame, w)
      end
    end
    collectgarbage("collect")
    collectgarbage("collect")
    return collectgarbage("count") - before
  end

  -- Compile the traces of all three variants first: LuaJIT counts trace
  -- memory in collectgarbage("count"), once.
  local warm = recorder.new({ arena = "g3_showcase", seed = 1 })
  local warm_ref = replay.new_recording({ arena = "g3_showcase", seed = 1 })
  session(3000)
  session(3000, function(frame, w)
    recorder.record(warm, frame, w)
    replay.record(warm_ref, frame, w)
  end)

  -- a 600 s session at 60 Hz, and twice that
  for _, ticks in ipairs({ 36000, 72000 }) do
    it(
      ("%d ticks of stress input: the compact recording stays far inside 256 KiB"):format(ticks),
      function()
        local base = session(ticks)
        local r = recorder.new({ arena = "g3_showcase", seed = 1 })
        local compact = session(ticks, function(frame, w)
          recorder.record(r, frame, w)
        end)
        local ref = replay.new_recording({ arena = "g3_showcase", seed = 1 })
        local plain = session(ticks, function(frame, w)
          replay.record(ref, frame, w)
        end)
        -- the world itself does not grow (control for the two measurements)
        assert.is_true(math.abs(base) < 32, ("world alone grew %.1f KiB"):format(base))
        -- the plain replay tables are the growth the perf capture found
        assert.is_true(
          plain - base > 4 * perf.HEAP_GROWTH_MAX_KIB,
          ("replay.record grew %.1f KiB"):format(plain - base)
        )
        -- the compact recording keeps every tick in a fraction of the budget
        -- (about 1 byte per tick under this script)
        assert.is_true(
          compact - base < perf.HEAP_GROWTH_MAX_KIB / 2,
          ("session recorder grew %.1f KiB"):format(compact - base)
        )
        assert.are.equal(ticks, r.ticks)
        assert.are.same(ref.frames, recorder.full(r).frames)
        assert.are.same(ref.checkpoints, recorder.full(r).checkpoints)
      end
    )
  end
end)
