-- Presentation purity (G3 plan §7.5, §13.4; clarification C8). All eight
-- golden replays run through the arena app state's tick path, with the
-- presentation update (counters, effects, track animation) and a full
-- arena_view.draw through a recording love.graphics stub after every tick.
-- Asserted for every tick:
--   * a canonical serialisation of the world (tick, sim RNG state, counters,
--     cells, tanks, bullets, tuning, pending events, the world's key set)
--     and of the tick's drained events is byte-identical before and after
--     the presentation update and before and after the draw;
--   * every sprite draw has integer coordinates and no rotation, scale or
--     offset arguments, at colour (1, 1, 1, 1);
--   * the stub saw sprite draws for the tanks and rectangles for the
--     (placeholder) terrain and bullets.
-- And per replay: the checkpoint hashes equal the pure run and the golden.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local arena_state = require("src.app.states.arena")
local layout = require("src.render.layout")
local pres = require("config.presentation")
local gfx_stub = require("tests.render.gfx_stub")

local DIR = "tests/fixtures/replays/"
local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena }

-- The sorted key set of a table.
local function keys_of(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = tostring(k)
  end
  table.sort(keys)
  return keys
end

-- Canonical bytes of the authoritative world state and the tick's events:
-- core/serialize for every table, plus the cell codes (integers) joined.
local function snapshot(w, events)
  return serialize.encode({
    keys = keys_of(w),
    tick = w.tick,
    rng = w.rng:get_state(),
    next_bullet_id = w.next_bullet_id,
    player_level = w.player_level,
    arena_name = w.arena_name,
    ncells = #w.cells,
    tanks = w.tanks,
    bullets = w.bullets,
    tuning = w.tuning,
    pending = { count = w.events.count, items = w.events.items },
    events = events,
  }) .. "\ncells=" .. table.concat(w.cells, ",")
end

local function new_state(r)
  local ctx = {
    arena = r.arena,
    read_level = levels.read_arena,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  local st = arena_state.new(ctx)
  st:enter()
  if r.player_level ~= nil and r.player_level ~= st.player_level then
    st.player_level = r.player_level -- what F7 does: a restart at that level
    st:start()
  end
  return st
end

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

describe("presentation purity (eight goldens, full presentation attached)", function()
  local names = {}
  for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
    names[#names + 1] = path:match("([^/]+)%.lua$")
  end

  it("covers all eight golden replays", function()
    assert.are.equal(8, #names)
  end)

  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  for _, name in ipairs(names) do
    it(
      name .. ": the world, sim RNG and events are untouched; hashes equal the pure run",
      function()
        local r = assert(serialize.decode(assert(fs.read(DIR .. name .. ".lua"))))
        local pure = assert(replay.run(r, ACTIVE, OPTS))
        local st = new_state(r)
        -- derived renderer caches (animation, effects) never live on the world
        -- table (C8): the app's world has exactly the keys of the pure run's
        assert.are.same(keys_of(pure.world), keys_of(st.world))
        for _, t in ipairs(st.world.tanks) do
          assert.are.same(keys_of(pure.world.tanks[t.id]), keys_of(t))
        end
        assert.are.equal(r.seed, arena_state.SEED)
        assert.are.equal(r.player_level or ACTIVE.values.arena_player_level, st.world.player_level)
        if r.arena_id then
          assert.are.equal(r.arena_id, st.recording.arena_id)
        end

        local updates, draws, sprites = 0, 0, 0
        local last_events, after_update = {}, nil
        local present = st.present
        st.present = function(self, events)
          local before = snapshot(self.world, events)
          present(self, events)
          local after = snapshot(self.world, events)
          assert(
            before == after,
            ("%s tick %d: the presentation update changed the world"):format(name, self.world.tick)
          )
          last_events, after_update = events, after
          updates = updates + 1
        end

        for _, code in ipairs(replay.expand(r.frames)) do
          st:tick(replay.decode_frame(code))
          local w = st.world
          local rects0 = stub.counts.rectangle
          stub.clear()
          st:draw()
          -- The state right after the update is the state before the draw (the
          -- rest of the tick runs in between), so one snapshot covers both.
          assert(
            after_update == snapshot(w, last_events),
            ("%s tick %d: the draw changed the world"):format(name, w.tick)
          )
          draws = draws + 1

          local view = layout.build(w, pres.TILE_PX, pres.FIELD_X, pres.FIELD_Y)
          local blinking = 0
          for _, t in ipairs(view.tanks) do
            for _, f in ipairs(st.fx) do
              if f.type == "tank_hit" and f.tank == t.id and f.ttl % 4 >= 2 then
                blinking = blinking + 1
                break
              end
            end
          end
          local sd = stub.sprite_draws()
          assert(
            #sd == #view.tanks - blinking,
            ("%s tick %d: %d sprite draws"):format(name, w.tick, #sd)
          )
          for _, d in ipairs(sd) do
            assert(d.sprite, "a sprite draw outside the atlas rectangles")
            assert(d.n == 4, ("%s tick %d: draw with %d arguments"):format(name, w.tick, d.n))
            assert(
              is_int(d.x) and is_int(d.y),
              ("%s tick %d: sub-pixel sprite"):format(name, w.tick)
            )
            assert(d.color[1] == 1 and d.color[2] == 1 and d.color[3] == 1 and d.color[4] == 1)
          end
          sprites = sprites + #sd
          local rects = stub.counts.rectangle - rects0
          local need = #view.cells + #view.forest + 2 * #view.bullets
          assert(
            rects >= need,
            ("%s tick %d: %d rectangles < %d"):format(name, w.tick, rects, need)
          )
        end

        local n = #replay.expand(r.frames)
        assert.are.equal(n, updates)
        assert.are.equal(n, draws)
        assert.is_true(sprites >= n * 2) -- at least both players most ticks
        local got = replay.snapshot(st.recording, st.world).checkpoints
        assert.are.same(pure.checkpoints, got)
        assert.are.same(r.checkpoints, got)
        assert.are.same(keys_of(pure.world), keys_of(st.world))
      end
    )
  end
end)
