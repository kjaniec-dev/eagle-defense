-- Stage mode in the app (G4_PLAN §8, §15.5, §15.6): the stage smoke pin,
-- `--stage` / `--players`, the stage keys (F6 cycles stages, R restarts
-- after an outcome, F2 any time, F7 level), F8 stage recordings that replay,
-- the live stage HUD (reserve, on field, destroyed), the result overlay,
-- enemy sprites with Bastion armor stages, archetype projectile skins, the
-- HQ decor and its beacon, and enemy concealment in the forest.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local arena_state = require("src.app.states.arena")
local args = require("src.app.args")
local replay_store = require("src.app.replay_store")
local hud = require("src.ui.hud")
local arena_view = require("src.render.arena_view")
local fx = require("src.render.fx")
local lights = require("src.render.lights")
local stage_mod = require("src.sim.stage")
local sim = require("src.sim.sim")
local gfx_stub = require("tests.render.gfx_stub")

local ACTIVE = tuning.load()
local OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }

local IDLE = {
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
}

-- The frozen G4 stage behaviour: rules 1 explicitly (the app's stage default is
-- the G5 rules 2; tests/app/campaign_flow_spec.lua covers that).
local function new_state(stage, players, rules)
  local ctx = {
    stage = stage,
    players = players,
    rules = rules or 1,
    saved = {},
    read_level = levels.read_arena,
    read_stage = levels.read_stage,
    quit = function() end,
  }
  ctx.save_replay = function(rec)
    ctx.saved[#ctx.saved + 1] = rec
    return "mem:" .. #ctx.saved
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st, ctx
end

local function run_to_outcome(st)
  for _ = 1, 20000 do
    if st.world.outcome then
      return
    end
    st:tick(IDLE)
  end
  error("no outcome")
end

describe("stage mode", function()
  it("ends the 120-tick stage smoke script with the outcome pinned for tools/smoke.sh", function()
    local st = new_state(1, 2)
    local kinds = {}
    local present = st.present
    st.present = function(self, events)
      for _, e in ipairs(events) do
        kinds[e.type] = (kinds[e.type] or 0) + 1
      end
      return present(self, events)
    end
    for tick = 1, 120 do
      st:tick(args.stage_smoke_frame(tick))
    end
    local info = st:smoke_info()
    local line = ("p1=%s p2=%s hash=%s"):format(info.p1, info.p2, info.hash)
    local pinned = fs.read("tools/lib/smoke_expect.sh"):match('SMOKE_EXPECT_STAGE01_120="([^"]+)"')
    assert.are.equal(pinned, line)
    assert.are.equal("stage01-2p", info.arena)
    -- what the script is for: the spawner and the first enemy are real
    assert.are.equal(1, kinds.enemy_spawn_marker)
    assert.are.equal(1, kinds.tank_spawn)
    assert.is_true((kinds.terrain_destroyed or 0) >= 1)
    assert.are.equal("enemy", st.world.tanks[3].kind)
  end)

  it("reproduces the Stage 41 rules-3 non-Classic smoke pin", function()
    local st = new_state(41, 2, 3)
    for tick = 1, 120 do
      st:tick(args.stage_smoke_frame(tick))
    end
    local info = st:smoke_info()
    local line = ("p1=%s p2=%s hash=%s"):format(info.p1, info.p2, info.hash)
    local pinned = fs.read("tools/lib/smoke_expect.sh")
      :match('SMOKE_EXPECT_STAGE41_R3_120="([^"]+)"')
    assert.are.equal(pinned, line)
    assert.are.equal("stage41-2p", info.arena)
    assert.are.equal("stronghold", st.env)
    assert.are.equal(3, st.world.rules)
  end)

  it("parses --stage and --players and refuses invalid combinations", function()
    local o = args.parse({ "--stage=2", "--players=2" })
    assert.are.same({ 2, 2 }, { o.stage, o.players })
    assert.are.equal(1, args.parse({ "--stage=1" }).players)
    for _, bad in ipairs({
      { "--stage=51" },
      { "--stage=51" },
      { "--stage=0" },
      { "--stage=1", "--players=3" },
      { "--players=2" },
      { "--stage=1", "--arena=g1_arena" },
      { "--stage=1", "--hud-preview" },
    }) do
      assert.has_error(function()
        args.parse(bad)
      end)
    end
    -- the perf workload combination is accepted
    local p = args.parse({ "--perf=600", "--stage=2", "--players=2" })
    assert.are.same({ 600, 2, 2 }, { p.perf, p.stage, p.players })
  end)

  it("in 1P has no P2 tank, reports p2 as '-', and ignores P2 input", function()
    local st = new_state(1, 1)
    for tick = 1, 60 do
      st:tick(args.stage_smoke_frame(tick))
    end
    local info = st:smoke_info()
    assert.are.equal("-", info.p2)
    assert.are.equal("stage01-1p", info.arena)
    for _, t in ipairs(st.world.tanks) do
      assert.are_not.equal(2, t.slot)
    end
  end)

  it("F6 cycles the stages, F2 restarts, R restarts only after an outcome", function()
    -- a two-stage cycle (rules 1 reads the app's order), whatever the
    -- campaign holds
    local order = arena_state.STAGES
    arena_state.STAGES = { 1, 2 }
    finally(function()
      arena_state.STAGES = order
    end)
    local st = new_state(1, 2)
    assert.are.equal(1, st.world.stage)
    st:keypressed("f6")
    assert.are.equal(2, st.world.stage)
    assert.are.equal(2, st.world.players)
    st:keypressed("f6")
    assert.are.equal(1, st.world.stage)
    for _ = 1, 30 do
      st:tick(IDLE)
    end
    local w = st.world
    st:keypressed("r") -- no outcome yet: ignored
    assert.are.equal(w, st.world)
    st:keypressed("f2")
    assert.are_not.equal(w, st.world)
    assert.are.equal(0, st.world.tick)
    run_to_outcome(st)
    w = st.world
    st:keypressed("r")
    assert.are_not.equal(w, st.world)
    assert.is_nil(st.world.outcome)
    -- F7 sets the players' level in stage mode too
    st:keypressed("f7")
    assert.are.equal(1, st.world.player_level)
    assert.are.equal(1, st.world.tanks[1].level)
  end)

  it("F8 saves a stage recording (stageNN name, stage header) that replays", function()
    local st, ctx = new_state(2, 2)
    st:keypressed("f7") -- level 1, recorded
    for tick = 1, 400 do
      st:tick(args.stage_smoke_frame(tick))
    end
    st:keypressed("f8")
    local rec = assert(ctx.saved[1])
    assert.are.same({ 2, 2, 1 }, { rec.stage, rec.players, rec.player_level })
    assert.is_nil(rec.arena)
    assert.are.equal("stage02", replay_store.prefix(rec))
    assert.is_true(replay.verify(serialize.decode(serialize.encode(rec)), ACTIVE, OPTS))
    -- the store names the file after the stage
    local fake = {
      createDirectory = function()
        return true
      end,
      getInfo = function()
        return nil
      end,
      write = function()
        return true
      end,
      getSaveDirectory = function()
        return "/save"
      end,
    }
    local path = assert(replay_store.save(fake, rec, "20261207-120000"))
    assert.matches("/save/replays/stage02%-20261207%-120000%-t400%.lua$", path)
  end)

  describe("1P stage: P2 input is neutral for the sim and F8 (G4 review P2-1)", function()
    -- P1 plays the stage smoke script; P2 holds a direction and fires.
    local function noisy_frame(tick)
      local base = args.stage_smoke_frame(tick)
      return {
        {
          dir = base[1].dir,
          fire = base[1].fire,
          fire_pressed = base[1].fire_pressed,
          pause_pressed = false,
        },
        {
          dir = ({ "left", "up", "right", "down" })[tick % 4 + 1],
          fire = true,
          fire_pressed = tick % 7 == 1,
          pause_pressed = false,
        },
      }
    end
    local function neutral_frame(tick)
      local f = noisy_frame(tick)
      f[2] = { dir = nil, fire = false, fire_pressed = false, pause_pressed = false }
      return f
    end
    local function copy_frame(f)
      local out = {}
      for p = 1, 2 do
        out[p] = {
          dir = f[p].dir,
          fire = f[p].fire,
          fire_pressed = f[p].fire_pressed,
          pause_pressed = f[p].pause_pressed,
        }
      end
      return out
    end
    -- F8 through the real state path and the real store; the written bytes
    -- are captured, then decoded like a file read back from disk.
    local function save_bytes(st, ctx)
      local written = {}
      local fake = {
        createDirectory = function()
          return true
        end,
        getInfo = function()
          return nil
        end,
        write = function(name, data)
          written[#written + 1] = { name = name, data = data }
          return true
        end,
        getSaveDirectory = function()
          return "/save"
        end,
      }
      ctx.save_replay = function(rec)
        return replay_store.save(fake, rec, "20261208-120000")
      end
      st:keypressed("f8")
      assert.are.equal(1, #written)
      assert.are.equal("REPLAY SAVED", st.save_status.text)
      return serialize.decode(written[1].data)
    end
    local TICKS = 600

    it("saves a 1P recording that verifies and matches neutral P2 input", function()
      local st, ctx = new_state(1, 1)
      local ref, ref_ctx = new_state(1, 1)
      for tick = 1, TICKS do
        local f = noisy_frame(tick)
        local before = copy_frame(f)
        st:tick(f)
        -- the caller's InputFrame is not modified
        assert.are.same(before, f)
        ref:tick(neutral_frame(tick))
      end
      local rec = save_bytes(st, ctx)
      assert.are.same({ 1, 1 }, { rec.stage, rec.players })
      -- the recording passes the unweakened validator and verifies
      assert.is_true(replay.check(rec))
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
      for _, r in ipairs(rec.frames) do
        assert.are.equal("...", r[1]:sub(4, 6))
      end
      -- P1 input was recorded (the script moves and fires)
      local p1_input = false
      for _, r in ipairs(rec.frames) do
        p1_input = p1_input or r[1]:sub(1, 3) ~= "..."
      end
      assert.is_true(p1_input)
      -- the same simulation as with neutral P2 input
      local ref_rec = save_bytes(ref, ref_ctx)
      assert.are.same(ref_rec.checkpoints, rec.checkpoints)
      assert.are.same(ref_rec.frames, rec.frames)
      assert.are.equal(sim.hash(ref.world), sim.hash(st.world))
    end)

    it("2P stages and the arenas still record and play P2 input", function()
      local function p2_codes(rec)
        local n = 0
        for _, r in ipairs(rec.frames) do
          if r[1]:sub(4, 6) ~= "..." then
            n = n + r[2]
          end
        end
        return n
      end
      local st, ctx = new_state(1, 2)
      local ref = new_state(1, 2)
      for tick = 1, TICKS do
        st:tick(noisy_frame(tick))
        ref:tick(neutral_frame(tick))
      end
      local rec = save_bytes(st, ctx)
      assert.is_true(replay.verify(rec, ACTIVE, OPTS))
      assert.are.equal(TICKS, p2_codes(rec)) -- P2 held a direction every tick
      -- and P2 input changed the simulation
      assert.are_not.equal(sim.hash(ref.world), sim.hash(st.world))
      -- an arena (not a stage) keeps P2 input as before
      local actx = {
        arena = "g2_terrain",
        read_level = levels.read_arena,
        read_stage = levels.read_stage,
        quit = function() end,
      }
      local ast = arena_state.new(actx)
      ast:enter()
      for tick = 1, 120 do
        ast:tick(noisy_frame(tick))
      end
      local arec = save_bytes(ast, actx)
      assert.is_true(replay.verify(arec, ACTIVE, OPTS))
      assert.are.equal(120, p2_codes(arec))
    end)
  end)

  it("the live HUD numbers follow the spawner: reserve, on field, destroyed", function()
    local st = new_state(1, 1)
    local n = hud.stage_numbers(st.world)
    assert.are.same({ 20, 20, 0, 0 }, { n.reserve, n.total, n.on_field, n.destroyed })
    st:tick(IDLE) -- tick 1: the first marker begins
    n = hud.stage_numbers(st.world)
    assert.are.same({ 19, 0 }, { n.reserve, n.on_field })
    for _ = 1, 60 do
      st:tick(IDLE)
    end
    n = hud.stage_numbers(st.world)
    assert.are.equal(1, n.on_field)
    assert.are.equal(stage_mod.on_field(st.world), n.on_field)
  end)

  describe("drawing", function()
    local stub, restore
    before_each(function()
      stub, restore = gfx_stub.install()
      arena_view.reset()
    end)
    after_each(function()
      restore()
      arena_view.reset()
    end)

    local function ui_draws_in(box)
      local n = 0
      for _, d in ipairs(stub.sprite_draws(nil, "ui")) do
        if d.x >= box[1] and d.y >= box[2] and d.x < box[1] + box[3] and d.y < box[2] + box[4] then
          n = n + 1
        end
      end
      return n
    end

    it("draws the result overlay only once the stage has an outcome", function()
      local st = new_state(2, 1)
      for _ = 1, 30 do
        st:tick(IDLE)
      end
      stub.clear()
      st:draw()
      assert.are.equal(0, ui_draws_in(hud.RESULT_BOX))
      run_to_outcome(st)
      stub.clear()
      st:draw()
      local title = hud.RESULT[st.world.outcome].title
      -- one glyph per character (the ui atlas has a space glyph) of the
      -- title and the hint
      local chars = #(title .. hud.RESULT_HINT)
      assert.are.equal(chars, ui_draws_in(hud.RESULT_BOX))
      -- the HQ decor shows the destroyed variant, and its beacon is out
      assert.are.equal("defeat", st.world.outcome)
      assert.are.equal("destroyed", st.pres.hq.variant)
      local hq = 0
      for _, d in ipairs(stub.sprite_draws(nil, "units")) do
        if d.sprite.name == "hq" then
          hq = hq + 1
          assert.are.equal("destroyed", d.sprite.variant)
        end
      end
      assert.is_true(hq >= 1)
    end)

    it("draws enemies with their archetype sprite and Bastion with its armor stage", function()
      local st = new_state(2, 2)
      local seen = {}
      for _ = 1, 3000 do
        st:tick(IDLE)
        if st.world.outcome then
          break
        end
        local enemies = {}
        for _, t in ipairs(st.world.tanks) do
          if t.kind == "enemy" and t.present then
            enemies[#enemies + 1] = t
          end
        end
        if #enemies > 0 and st.world.tick % 30 == 0 then
          stub.clear()
          st:draw()
          for _, t in ipairs(enemies) do
            local name, variant = arena_view.tank_sprite(t, st.pres.skins)
            local want = (
              { basic = "sentinel", fast = "wasp", power = "hammer", armor = "bastion" }
            )[t.archetype]
            assert.are.equal(want, name)
            if t.archetype == "armor" then
              assert.are.equal(({ "s1", "s2", "s3", "s4" })[t.hp], variant)
            else
              assert.are.equal("enemy", variant)
            end
            seen[name .. "/" .. variant] = true
          end
        end
      end
      assert.is_true(next(seen) ~= nil)
    end)

    it("maps every armor stage and every enemy projectile skin from config", function()
      local function tank(hp)
        return { kind = "enemy", archetype = "armor", hp = hp, facing = "up", id = 3 }
      end
      for hp, v in ipairs({ "s1", "s2", "s3", "s4" }) do
        local name, variant = arena_view.tank_sprite(tank(hp))
        assert.are.same({ "bastion", v }, { name, variant })
      end
      local tu = ACTIVE.values
      local function bullet(archetype, speed)
        return { faction = "enemy", archetype = archetype, speed = speed }
      end
      -- the skin follows the archetype, never the speed (C3)
      assert.are.equal(
        "power",
        arena_view.bullet_variant(bullet("power", tu.bullet_speed_fast), tu)
      )
      assert.are.equal("enemy", arena_view.bullet_variant(bullet("fast", tu.bullet_speed_fast), tu))
      assert.are.equal(
        "enemy",
        arena_view.bullet_variant(bullet("basic", tu.bullet_speed_normal), tu)
      )
      assert.are.equal("enemy", arena_view.bullet_variant({ faction = "enemy", speed = 17 }, tu))
      -- every enemy sprite and stage exists in the frozen units atlas
      local units = assert(serialize.decode(assert(fs.read("assets/sprites/units.lua"))))
      for _, sv in ipairs(arena_view.enemy_sprites()) do
        assert.is_table(units.sprites[sv[1]].rects[sv[2]], sv[1] .. "/" .. sv[2])
      end
      assert.are.equal(7, #arena_view.enemy_sprites())
    end)

    it("lights the HQ beacon only while the HQ stands", function()
      local st = new_state(1, 1)
      local function beacons()
        local ls = lights.collect(lights.new(), {
          cells = st.world.cells,
          fx0 = 164,
          fy0 = 24,
          bullets = {},
          fx = st.pres.fx,
          decor = st.pres.decor,
          tick = 0,
          flash = "full",
          preset = require("config.lighting").presets.balanced,
          sources = require("config.lighting").sources,
          bloom = true,
        })
        local n = 0
        for i = 1, ls.n do
          if ls.lights[i].kind == "beacon" then
            n = n + 1
          end
        end
        return n
      end
      assert.are.equal(1, beacons())
      st.pres.hq.variant = "destroyed"
      assert.are.equal(0, beacons())
    end)
  end)

  it("explodes a destroyed enemy at its event box after it left the tank list", function()
    local w = {
      tanks = {},
      cells = {},
      tuning = ACTIVE.values,
    }
    for i = 1, 52 * 52 do
      w.cells[i] = 0
    end
    local st = fx.new(1)
    fx.update(st, {
      {
        type = "tank_destroyed",
        tank = 7,
        archetype = "basic",
        x = 1024,
        y = 1024,
        hit_x = 1100,
        hit_y = 1280,
        by = 1,
      },
    }, w)
    local fireballs = 0
    for _, p in ipairs(st.pool) do
      if p.on and p.sprite == "fireball" then
        fireballs = fireballs + 1
        local x, y = fx.position(p)
        -- centred on the 24 px box at (96, 96)
        assert.are.same({ 96 + 12 - 20, 96 + 12 - 20 }, { x, y })
      end
    end
    assert.are.equal(1, fireballs)
  end)

  it("hides a destroyed enemy's explosion under the forest canopy (T2)", function()
    local w = { tanks = {}, cells = {}, tuning = ACTIVE.values }
    local forest = require("src.sim.terrain").CODE.forest
    for i = 1, 52 * 52 do
      w.cells[i] = forest
    end
    local st = fx.new(1)
    fx.update(st, {
      {
        type = "tank_destroyed",
        tank = 7,
        archetype = "basic",
        x = 1024,
        y = 1024,
        hit_x = 1100,
        hit_y = 1100,
      },
    }, w)
    local n = 0
    for _, p in ipairs(st.pool) do
      if p.on then
        n = n + 1
        assert.is_true(p.concealed)
      end
    end
    assert.is_true(n > 0)
  end)
end)
