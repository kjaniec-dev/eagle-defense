-- Presentation purity (G3 plan §7.5, §13.4; clarification C8). All eleven
-- golden replays (the nine G1-G3 ones and the two G4 stage goldens, which
-- run in stage mode) run through the arena app state's tick path, with the
-- full G3 R2 presentation update (counters, effects and particles, decals,
-- track animation, the terrain view's dirty tracking) and a full
-- arena_view.draw (terrain cache, animated layer, shadows, tanks, bullets
-- and trails, particles, canopy, post blit, HUD, debug strip) through a
-- recording love.graphics stub after every tick. Asserted for every tick:
--   * a canonical serialisation of the world (tick, sim RNG state, counters,
--     cells, tanks, bullets, tuning, pending events, the world's key set)
--     and of the tick's drained events is byte-identical before and after
--     the presentation update and before and after the draw;
--   * every sprite draw has integer coordinates and no rotation, scale or
--     offset arguments; every draw into the world canvas is at colour
--     (1, 1, 1, 1) (texels land unchanged; the HUD tints glyphs with exact
--     palette colours on the screen canvas);
--   * the pipeline really looked at the world: one units sprite per present
--     tank (or its hit flash), a projectile sprite and trail per bullet,
--     the animated terrain batch, the canopy and exactly one draw of the
--     world canvas with blend mode `replace` (through the composite shader
--     on the lit path, R3) and no `multiply` blend (C2).
-- And per replay: the checkpoint hashes equal the pure run and the golden.

local audio = require("src.audio")
local null_audio = require("src.audio.backend_null")
local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local recorder = require("src.app.session_recorder")
local tuning = require("src.sim.tuning")
local arena_state = require("src.app.states.arena")
local layout = require("src.render.layout")
local pres = require("config.presentation")
local gfx_stub = require("tests.render.gfx_stub")
local fx = require("src.render.fx")
local arena_view = require("src.render.arena_view")
local conceal = require("src.render.conceal")
local progress_fx = require("src.render.progress_fx")
local rules_mod = require("src.sim.rules")

local DIR = "tests/fixtures/replays/"
local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }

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
    audio = audio.new({ backend_factory = null_audio.new }),
    arena = r.arena,
    stage = r.stage,
    players = r.players,
    rules = r.stage and (r.rules or 1) or nil,
    -- a rules-2 or rules-3 golden is opened at its recorded entry state (as the app and
    -- render-check do); rules-1 files have none
    entry = rules_mod.has_progression(r.rules)
        and { carry = r.carry, item_kinds = r.item_kinds, seed = r.seed }
      or nil,
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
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

-- Hit-flash derived images expected this frame (skinned dummies and enemies).
local function skin_flashes_expected(view, st)
  local n = 0
  for _, t in ipairs(view.tanks) do
    local derived = st.pres.skins[t.id] or t.kind == "enemy"
    if derived and fx.flashing(st.pres.fx, t.id) then
      n = n + 1
    end
  end
  return n
end

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

describe("presentation purity (all goldens, full presentation attached)", function()
  local names = {}
  for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
    names[#names + 1] = path:match("([^/]+)%.lua$")
  end

  it("covers all eleven legacy, three G5, three G6 and four G7 goldens", function()
    local legacy, g5, g6, g7, stages = 0, 0, 0, 0, 0
    for _, name in ipairs(names) do
      if name:find("_g5_", 1, true) then
        g5 = g5 + 1
      elseif name:find("_g6_", 1, true) then
        g6 = g6 + 1
      elseif name:find("_g7_", 1, true) then
        g7 = g7 + 1
      else
        legacy = legacy + 1
        if name:match("^stage") then
          stages = stages + 1
        end
      end
    end
    assert.are.equal(11, legacy)
    assert.are.equal(2, stages)
    assert.are.equal(3, g5)
    assert.are.equal(3, g6)
    assert.are.equal(4, g7)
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
        if not rules_mod.has_progression(r.rules) then
          assert.are.equal(r.seed, arena_state.SEED)
          assert.are.equal(
            r.player_level or ACTIVE.values.arena_player_level,
            st.world.player_level
          )
        end
        if r.arena_id then
          assert.are.equal(r.arena_id, st.recording.header.arena_id)
        end
        if r.stage_id then
          assert.are.equal(r.stage_id, st.recording.header.stage_id)
          assert.are.equal(r.players, st.recording.header.players)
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
          local flashing = 0
          for _, t in ipairs(view.tanks) do
            if t.kind ~= "player" and fx.flashing(st.pres.fx, t.id) then
              flashing = flashing + 1
            end
          end
          local sd = stub.sprite_draws(nil, "units")
          -- the HUD portraits add one units draw per present player
          local portraits = 0
          for _, t in ipairs(w.tanks) do
            if t.kind == "player" and t.present then
              portraits = portraits + 1
            end
          end
          -- decor (the showcase HQ emblem) adds one units draw per entry
          -- G5 (rules 2): a carrier's flash and the Clock's ice tint are derived
          -- images drawn in place of the tank's units sprite; only enemies
          -- with a ramp can do so, never in a rules-1 world
          local ramped = 0
          for _, t in ipairs(view.tanks) do
            if
              w.prog
              and progress_fx.tank_ramp(t, w.tick, st.flash or "full", w.prog.clock or 0)
            then
              ramped = ramped + 1
            end
          end
          local derived_tints = #stub.sprite_draws(nil, "skin_tint")
          assert(
            derived_tints >= 0 and derived_tints <= ramped,
            ("%s tick %d: %d tints"):format(name, w.tick, derived_tints)
          )
          local expected_units = #view.tanks - flashing + portraits + #st.pres.decor - derived_tints
          if st.overlay and st.overlay.kind == "tally" then
            -- the tally overlay (G5) draws the 24 px unit sprites of its
            -- archetype rows on top of the frozen field
            assert(
              #sd >= expected_units,
              ("%s tick %d: %d units sprite draws"):format(name, w.tick, #sd)
            )
          else
            assert(
              #sd == expected_units,
              ("%s tick %d: %d units sprite draws"):format(name, w.tick, #sd)
            )
          end
          -- each flashing skinned dummy and G4 enemy draws its derived
          -- flash (full mode)
          local skin_flashes = skin_flashes_expected(view, st)
          assert.are.equal(skin_flashes, #stub.sprite_draws(nil, "skin_flash"))
          local world_canvas = arena_view.world_canvas()
          local all = {}
          for _, d in ipairs(stub.sprite_draws()) do
            -- light and emissive stamps and shade masks are built at run
            -- time (R3); they only ever go into the post canvases
            if stub.calls_image_data(d) then
              assert(d.canvas ~= world_canvas, "a light stamp drawn into the world canvas")
            else
              all[#all + 1] = d
            end
          end
          for _, d in ipairs(all) do
            assert(d.sprite, "a sprite draw outside the atlas rectangles")
            assert(d.n == 4, ("%s tick %d: draw with %d arguments"):format(name, w.tick, d.n))
            assert(
              is_int(d.x) and is_int(d.y),
              ("%s tick %d: sub-pixel sprite"):format(name, w.tick)
            )
            if d.canvas == world_canvas then
              assert(d.color[1] == 1 and d.color[2] == 1 and d.color[3] == 1 and d.color[4] == 1)
            end
          end
          sprites = sprites + #sd
          local bullets = 0
          for _, d in ipairs(all) do
            local n = d.sprite.name
            if n == "bullet_v" or n == "bullet_h" or n == "trail_v" or n == "trail_h" then
              bullets = bullets + 1
            end
          end
          -- sprite + trail in "bullets", and again (at least once, at most
          -- once per overlapped non-forest cell) in "bullets_over" (T3)
          local shown = 0 -- projectiles not fully hidden in the forest
          for _, b in ipairs(view.bullets) do
            local cls =
              conceal.classify(w.cells, b.x - pres.FIELD_X, b.y - pres.FIELD_Y, b.size, b.size)
            shown = shown + (cls == "hidden" and 0 or 1)
          end
          assert(
            bullets >= 2 * #view.bullets + 2 * shown and bullets <= 2 * #view.bullets + 12 * shown,
            ("%s tick %d: %d projectile draws for %d bullets"):format(
              name,
              w.tick,
              bullets,
              #view.bullets
            )
          )
          local batches = stub.draws_of("SpriteBatch")
          assert(#batches >= 1, "the animated terrain layer was not drawn")
          local blits, canopy = 0, 0
          local post = arena_view.post_state()
          local lit = false
          for _, pass in ipairs(post.executed) do
            lit = lit or pass == "composite"
          end
          for _, c in ipairs(stub.draws_of("Canvas")) do
            if c.args[1] == world_canvas then
              blits = blits + 1
              assert.are.equal("replace", c.blend)
              -- C2: the world reaches the screen exactly once, through the
              -- composite shader (lit) or the plain blit (lights off)
              assert.are.equal(lit and post.shaders.composite or nil, c.shader)
            elseif c.canvas == world_canvas then
              canopy = canopy + 1
            end
          end
          assert.are.equal(1, blits) -- exactly one post blit per frame
          assert.is_true(canopy >= 2) -- terrain cache and canopy into the world
          for _, b in ipairs(stub.blend_log) do
            assert.are_not.equal("multiply", b[1])
          end
          local _ = rects0
        end
        -- derived renderer caches (animation, effects) never live on the world
        -- table (C8): at the end of the run the app's world has exactly the
        -- keys of the pure run's (a stage adds outcome keys during play)
        assert.are.same(keys_of(pure.world), keys_of(st.world))
        -- by id: ids are not array indexes in a stage (G4 C4)
        local pure_by_id = {}
        for _, t in ipairs(pure.world.tanks) do
          pure_by_id[t.id] = t
        end
        for _, t in ipairs(st.world.tanks) do
          assert.are.same(keys_of(pure_by_id[t.id]), keys_of(t))
        end

        local n = #replay.expand(r.frames)
        assert.are.equal(n, updates)
        assert.are.equal(n, draws)
        assert.is_true(sprites >= n * 2) -- at least both players most ticks
        local got = recorder.snapshot(st.recording, st.world).checkpoints
        local want_pure, want_golden = pure.checkpoints, r.checkpoints
        if r.rules == 2 and pure.world.outcome then
          -- G5 review P2-3: the app freezes a finished rules-2 stage at its
          -- outcome (no sim.step, no recording afterwards), while the golden
          -- file (unchanged) keeps the 60 recorded ticks after it. The app
          -- stops exactly at the outcome tick: its recording equals the pure
          -- replay of the first `stop` ticks (grid checkpoints plus the final
          -- one at `stop`), whose grid checkpoints are the golden's, and
          -- nothing ticked after.
          local stop = pure.world.outcome_tick
          assert.are.equal(stop, st.world.tick)
          assert.are.equal(stop, st.recording.ticks)
          local cut = {}
          for k, v in pairs(r) do
            cut[k] = v
          end
          cut.frames = {}
          local left = stop
          for _, run in ipairs(r.frames) do
            if left > 0 then
              local take = math.min(run[2], left)
              cut.frames[#cut.frames + 1] = { run[1], take }
              left = left - take
            end
          end
          local pure_cut = assert(replay.run(cut, ACTIVE, OPTS))
          assert.are.equal(stop, pure_cut.world.tick)
          want_pure = pure_cut.checkpoints
          want_golden = {}
          for _, cp in ipairs(r.checkpoints) do
            if cp[1] <= stop then
              want_golden[#want_golden + 1] = cp
            end
          end
          assert.is_true(#want_golden > 0 and #want_golden < #r.checkpoints)
          -- the golden's grid checkpoints up to the outcome are a prefix of the run
          for i, cp in ipairs(want_golden) do
            assert.are.same(cp, got[i])
          end
          assert.are.equal(#want_golden + 1, #got) -- + the final one at the outcome tick
          assert.are.equal(stop, got[#got][1])
          want_golden = nil
        else
          assert.are.equal(n, st.world.tick)
        end
        assert.are.same(want_pure, got)
        if want_golden then
          assert.are.same(want_golden, got)
        end
        assert.are.same(keys_of(pure.world), keys_of(st.world))
      end
    )
  end
end)

-- G5 (WP6b): rules-2 worlds. The arena state does not host the session yet,
-- so the real sim and the real presentation are wired here the way the app
-- wires them (sim.step, drain the events, presentation.update, arena_view
-- .draw). A rules-2 world carries the progression state, the power-up, the
-- shovel and the Clock, so the snapshot covers `prog` and `item_kinds` too.
describe("presentation purity: rules-2 worlds (G5 presentation attached)", function()
  local G = require("tests.render.g5_helpers")
  local sim = require("src.sim.sim")
  local presentation = require("src.render.presentation")
  local powerups = require("src.sim.powerups")
  local plan = require("src.render.terrain_plan")

  local function g5_snapshot(w, events)
    return serialize.encode({
      keys = keys_of(w),
      tick = w.tick,
      rng = w.rng:get_state(),
      next_bullet_id = w.next_bullet_id,
      tanks = w.tanks,
      bullets = w.bullets,
      tuning = w.tuning,
      prog = w.prog,
      item_kinds = w.item_kinds,
      pending = { count = w.events.count, items = w.events.items },
      events = events,
    }) .. "\ncells=" .. table.concat(w.cells, ",")
  end

  -- The same fixture in every world: a power-up under P1's start tile
  -- (collected by the sim once WP3 runs, otherwise just drawn), a carrier, the
  -- Clock and a Shovel in its warning window over a steel enclosure.
  local function fixture()
    local w, built = G.world({ players = 2 })
    local p1 = G.player(w, 1)
    powerups.place(w, "grenade", p1.x, p1.y)
    G.enemy(w, "armor", 8 * 256, 3 * 256, { carrier = true })
    G.enemy(w, "fast", 3 * 256, 3 * 256)
    w.prog.clock = 90
    w.prog.shovel.left = 120
    for i = 1, 8 do
      w.prog.shovel.blocks[i] = "steel"
      for _, idx in ipairs(plan.block_cells(i)) do
        w.cells[idx] = require("src.sim.terrain").CODE.steel
      end
    end
    return w, built
  end

  local function frame_for(tick)
    return {
      [1] = {
        dir = tick % 40 < 20 and "up" or "left",
        fire = tick % 7 == 0,
        fire_pressed = tick % 7 == 0,
      },
      [2] = { dir = nil, fire = tick % 11 == 0, fire_pressed = tick % 11 == 0 },
    }
  end

  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  it("never changes the world, the RNG or the events; sim hashes equal the pure run", function()
    local pure = fixture()
    local w, built = fixture()
    local st = G.state(w, { built = built })
    local TICKS = 240
    local drawn_ramps, rings, items = {}, 0, 0
    for tick = 1, TICKS do
      sim.step(pure, frame_for(tick))
      sim.step(w, frame_for(tick))
      local events = w.events:drain()
      local before = g5_snapshot(w, events)
      presentation.update(st.pres, events, w)
      assert(
        before == g5_snapshot(w, events),
        ("tick %d: the update changed the world"):format(tick)
      )
      stub.clear()
      arena_view.draw(st)
      assert(before == g5_snapshot(w, events), ("tick %d: the draw changed the world"):format(tick))
      pure.events:drain()
      assert.are.equal(sim.hash(pure), sim.hash(w), "tick " .. tick)

      local world_canvas = arena_view.world_canvas()
      for _, d in ipairs(stub.sprite_draws()) do
        if not stub.calls_image_data(d) then
          assert(d.sprite, "a sprite draw outside the atlas rectangles")
          assert(d.n == 4, ("tick %d: draw with %d arguments"):format(tick, d.n))
          assert(is_int(d.x) and is_int(d.y), ("tick %d: sub-pixel sprite"):format(tick))
          if d.canvas == world_canvas then
            assert(d.color[1] == 1 and d.color[2] == 1 and d.color[3] == 1 and d.color[4] == 1)
          end
          if d.sprite.atlas == "skin_tint" then
            drawn_ramps[d.sprite.tint] = true
          elseif d.sprite.atlas == "items" and d.sprite.name == "shield" then
            rings = rings + 1
          elseif d.sprite.atlas == "items" and d.sprite.name == "powerup" then
            items = items + 1
          end
        end
      end
      for _, b in ipairs(stub.blend_log) do
        assert.are_not.equal("multiply", b[1])
      end
    end
    assert.are.equal(sim.hash(pure), sim.hash(w))
    -- the pipeline really looked at the G5 state
    assert.is_true(drawn_ramps.red and drawn_ramps.white, "the carrier flashed")
    assert.is_true(rings > 0, "shield rings were drawn")
    assert.is_true(drawn_ramps.ice or w.prog.clock == 0, "the Clock tint was drawn")
    -- derived renderer caches never live on the world: the key set is the pure run's
    assert.are.same(keys_of(pure), keys_of(w))
    assert.are.equal(0, st.pres.terrain.stats.recovered)
    local _ = items
  end)
end)
