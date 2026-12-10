-- G5 world presentation (WP6b; G5_PLAN §8.4, F4) through the real painter
-- graph (src/render/arena_view.lua) on the recording graphics stub, with
-- rules-2 stage worlds and test-owned fixture state (a shield, a carrier, a
-- power-up, the Clock, shovel blocks). Proves what is drawn, where, in which
-- layer and under which flash mode:
--   * the power-up is drawn above the forest canopy, with one light stamp and
--     one emissive stamp, and is the only thing drawn above it;
--   * the shield ring is part of the tanks layer (hidden by the canopy) on
--     both player colours, with no light or emissive stamp under the forest;
--   * the carrier flash and the Clock tint are derived tint sprites, follow
--     the sim tick, the three flash modes and forest concealment (also in the
--     lighting and emissive passes);
--   * the grenade flash is at most 6 ticks (full), dimmer (reduced), none
--     (off);
--   * every sprite draw is at integer pixels with no rotation or scale.

local gfx_stub = require("tests.render.gfx_stub")
local G = require("tests.render.g5_helpers")
local arena_view = require("src.render.arena_view")
local presentation = require("src.render.presentation")
local post_mod = require("src.render.post")
local lights = require("src.render.lights")
local lighting = require("config.lighting")
local pfx = require("src.render.progress_fx")
local powerups = require("src.sim.powerups")
local layout = require("src.render.layout")
local pres = require("config.presentation")

local FOREST = G.CODE.forest
local EMPTY = G.CODE.empty

local stub, restore
before_each(function()
  stub, restore = gfx_stub.install()
end)
after_each(function()
  restore()
end)

-- A 2P rules-2 world with an empty battlefield (HQ and tanks kept).
local function open_world(players)
  local w, built = G.world({ players = players or 2 })
  for i = 1, #w.cells do
    w.cells[i] = EMPTY
  end
  return w, built
end

-- Decoded sprite draws of one atlas into the world canvas, in draw order.
local function world_draws(atlas_name)
  local out = {}
  local wc = arena_view.world_canvas()
  for _, d in ipairs(stub.sprite_draws(nil, atlas_name)) do
    if d.canvas == wc then
      out[#out + 1] = d
    end
  end
  return out
end

-- Index (in stub.calls) of the draw of the terrain canopy canvas.
local function canopy_index(st)
  return G.find(stub.calls, function(c)
    return c.name == "draw" and c.args[1] == st.pres.terrain.canopy
  end)
end

-- Index of the first call that draws sprite `name` of `atlas_name`.
local function sprite_index(atlas_name, name, from)
  return G.find(stub.calls, function(c)
    if c.name ~= "draw" then
      return false
    end
    local a1, q = c.args[1], c.args[2]
    if type(a1) ~= "table" or a1.type ~= "Image" or type(q) ~= "table" or q.type ~= "Quad" then
      return false
    end
    local s = stub.sprite_of(q, a1)
    return s ~= nil and s.atlas == atlas_name and s.name == name
  end, from)
end

local function by_name(draws, name)
  local out = {}
  for _, d in ipairs(draws) do
    if d.sprite.name == name then
      out[#out + 1] = d
    end
  end
  return out
end

local function lit_settings()
  return post_mod.settings({ lights = true, bloom = true })
end

-- The light and emissive sources the last frame collected, by kind.
local function sources()
  local ls = arena_view.post_state().ls
  local l, e = {}, {}
  for i = 1, ls.n do
    l[ls.lights[i].kind] = (l[ls.lights[i].kind] or 0) + 1
  end
  for i = 1, ls.ne do
    e[ls.emissive[i].kind] = (e[ls.emissive[i].kind] or 0) + 1
  end
  return l, e, ls
end

describe("G5 items view: the power-up above the canopy (F4)", function()
  it("draws the icon at the tile, pulse frame from the tick, integer, no scale", function()
    local w = open_world(1)
    powerups.place(w, "grenade", 5 * 256, 4 * 256)
    local st = G.state(w)
    for _, tick in ipairs({ 0, 12, 24 }) do
      w.tick = tick
      G.draw(stub, st)
      local d = by_name(world_draws("items"), "powerup")
      assert.are.equal(1, #d)
      assert.are.same({
        atlas = "items",
        name = "powerup",
        variant = "grenade",
        dir = "up",
        frame = pfx.pulse_frame(tick, "full"),
      }, d[1].sprite)
      -- 24 px tile at (5, 4), the 20 px icon centred in it
      assert.are.equal(G.FX0 + 5 * 24 + 2, d[1].x)
      assert.are.equal(G.FY0 + 4 * 24 + 2, d[1].y)
      assert.are.equal(4, d[1].n)
      assert.are.same({ 1, 1, 1, 1 }, d[1].color)
    end
  end)

  it("draws nothing without a power-up, and nothing in an arena or rules-1 world", function()
    local w = open_world(1)
    local st = G.state(w)
    G.draw(stub, st)
    assert.are.equal(0, #by_name(world_draws("items"), "powerup"))
    local w1 = G.world({ players = 1, rules = 1 })
    G.draw(stub, G.state(w1))
    assert.are.equal(0, #world_draws("items"))
  end)

  it("each of the six kinds draws its own icon variant", function()
    for _, kind in ipairs(powerups.KINDS) do
      local w = open_world(1)
      powerups.place(w, kind, 3 * 256, 3 * 256)
      G.draw(stub, G.state(w))
      local d = by_name(world_draws("items"), "powerup")
      assert.are.equal(kind, d[1].sprite.variant)
    end
  end)

  it("is drawn after the canopy over a forest tile, while tanks stay below it", function()
    local w = open_world(2)
    G.fill(w, 6 * 24, 6 * 24, 7 * 24, 7 * 24, FOREST) -- the power-up's tile is forest
    local p1 = G.player(w, 1)
    G.fill(w, 4 * 24, 12 * 24, 5 * 24, 13 * 24, FOREST) -- P1's start tile (x 1024 -> px 96...)
    powerups.place(w, "star", 6 * 256, 6 * 256)
    local st = G.state(w)
    G.draw(stub, st)
    local canopy = assert(canopy_index(st))
    local item = assert(sprite_index("items", "powerup"))
    local tank = assert(sprite_index("units", "lancer"))
    assert.is_true(tank < canopy, "tanks are drawn below the canopy")
    assert.is_true(item > canopy, "the power-up is drawn above the canopy")
    local _ = p1
  end)

  it("is the only items-atlas sprite above the canopy (rings stay below it)", function()
    local w = open_world(2)
    powerups.place(w, "helmet", 6 * 256, 6 * 256)
    local st = G.state(w)
    G.draw(stub, st)
    local canopy = assert(canopy_index(st))
    for i = canopy + 1, #stub.calls do
      local c = stub.calls[i]
      local q = c.args[2]
      if
        c.name == "draw"
        and type(q) == "table"
        and q.type == "Quad"
        and c.canvas == arena_view.world_canvas()
      then
        local s = stub.sprite_of(q, c.args[1])
        if s and s.atlas == "items" then
          assert.are.equal("powerup", s.name)
        end
      end
    end
    -- both players are shielded at stage start: two rings, below the canopy
    local rings = by_name(world_draws("items"), "shield")
    assert.are.equal(2, #rings)
  end)

  it("emits exactly one light stamp and one emissive stamp, from the one stamp atlas", function()
    local w = open_world(1)
    powerups.place(w, "clock", 8 * 256, 8 * 256)
    G.fill(w, 8 * 24, 8 * 24, 9 * 24, 9 * 24, FOREST) -- even over forest: never concealed
    local st = G.state(w, { post = lit_settings() })
    G.draw(stub, st)
    local l, e = sources()
    assert.are.equal(1, l.powerup)
    assert.are.equal(1, e.powerup)
    -- the lighting pass is still one batch: every stamp from one image
    local post = arena_view.post_state()
    assert.is_truthy(post.stamp_image)
    local stamps = 0
    for _, c in ipairs(stub.calls) do
      if c.name == "draw" and (c.canvas == post.light or c.canvas == post.emissive) then
        if c.args[1] == post.stamp_image then
          stamps = stamps + 1
        end
      end
    end
    assert.is_true(stamps >= 2) -- the power-up's light and emissive stamps among them
    for _, c in ipairs(stub.calls) do
      if c.name == "draw" and c.canvas == post.emissive and c.args[1].type == "Image" then
        assert.are.equal(post.stamp_image, c.args[1]) -- one image: one batch
      end
    end
  end)

  it("honours the flash mode: off holds the pulse on frame 1", function()
    local w = open_world(1)
    powerups.place(w, "tank", 3 * 256, 3 * 256)
    local st = G.state(w, { flash = "off" })
    w.tick = 12
    G.draw(stub, st)
    assert.are.equal(1, by_name(world_draws("items"), "powerup")[1].sprite.frame)
  end)

  it("keeps the new items batches to two: rings together, the power-up", function()
    local w = open_world(2)
    powerups.place(w, "shovel", 8 * 256, 8 * 256)
    local st = G.state(w)
    G.draw(stub, st)
    local runs, last = 0, nil
    for _, c in ipairs(stub.calls) do
      if c.name == "draw" and c.canvas == arena_view.world_canvas() then
        local img = type(c.args[1]) == "table" and c.args[1].path or "?"
        local items = img == "assets/sprites/items.png"
        if items and last ~= "items" then
          runs = runs + 1
        end
        last = items and "items" or "other"
      end
    end
    assert.is_true(runs <= 2, "items atlas batches: " .. runs)
  end)
end)

describe("G5 shield overlay", function()
  it("rings both players in the same neutral sprite, at the tank's pixel box", function()
    local w = open_world(2)
    local st = G.state(w)
    G.draw(stub, st)
    local rings = by_name(world_draws("items"), "shield")
    assert.are.equal(2, #rings)
    local view = layout.build(w, pres.TILE_PX, pres.FIELD_X, pres.FIELD_Y)
    for _, t in ipairs(view.tanks) do
      local hit
      for _, r in ipairs(rings) do
        if r.x == t.x and r.y == t.y then
          hit = r
        end
      end
      assert.is_truthy(hit, "ring over tank " .. t.id)
      assert.are.equal("ring", hit.sprite.variant)
      assert.are.equal(pfx.shield_frame(w.tick, "full"), hit.sprite.frame)
      assert.are.equal(4, hit.n)
      assert.are.same({ 1, 1, 1, 1 }, hit.color)
    end
    -- the ring is the same sprite on P1 gold and P2 teal tanks
    assert.are.equal(rings[1].sprite.variant, rings[2].sprite.variant)
  end)

  it("follows tank.shield: gone at zero", function()
    local w = open_world(2)
    G.player(w, 1).shield = 0
    G.draw(stub, G.state(w))
    local rings = by_name(world_draws("items"), "shield")
    assert.are.equal(1, #rings)
    local p2 = G.player(w, 2)
    assert.are.equal(G.FX0 + layout.px(p2.x, 24), rings[1].x)
  end)

  it("animates from the sim tick: 3 frames in full, steady in off", function()
    local seen = {}
    for _, mode in ipairs({ "full", "off" }) do
      local w = open_world(1)
      local st = G.state(w, { flash = mode })
      seen[mode] = {}
      for tick = 0, 23 do
        w.tick = tick
        G.draw(stub, st)
        seen[mode][by_name(world_draws("items"), "shield")[1].sprite.frame] = true
      end
    end
    assert.is_true(seen.full[1] and seen.full[2] and seen.full[3])
    assert.is_true(seen.off[1] and not seen.off[2] and not seen.off[3])
  end)

  it("a tank under the forest shows the ring below the canopy and emits no stamp", function()
    local w = open_world(1)
    local p1 = G.player(w, 1)
    local x0, y0 = layout.px(p1.x, 24), layout.px(p1.y, 24)
    G.fill(w, x0, y0, x0 + 24, y0 + 24, FOREST)
    local st = G.state(w, { post = lit_settings() })
    G.draw(stub, st)
    local canopy = assert(canopy_index(st))
    assert.is_true(assert(sprite_index("items", "shield")) < canopy)
    local l, e = sources()
    assert.is_nil(l.shield)
    assert.is_nil(e.shield)
  end)

  it(
    "a visible shielded tank emits one light and one emissive; a half-hidden one only light",
    function()
      local w = open_world(1)
      local st = G.state(w, { post = lit_settings() })
      G.draw(stub, st)
      local l, e = sources()
      assert.are.equal(1, l.shield)
      assert.are.equal(1, e.shield)
      local w2 = open_world(1)
      local p1 = G.player(w2, 1)
      local x0, y0 = layout.px(p1.x, 24), layout.px(p1.y, 24)
      G.fill(w2, x0, y0, x0 + 12, y0 + 24, FOREST) -- the left half is forest
      G.draw(stub, G.state(w2, { post = lit_settings() }))
      l, e = sources()
      assert.are.equal(1, l.shield) -- masked light under the forest stencil
      assert.is_nil(e.shield) -- but no bloom
    end
  )
end)

-- Enemy fixtures: one carrier of each kind of look, away from the HQ.
local function carrier_world(carrier)
  local w = open_world(1)
  local t = G.enemy(w, "basic", 8 * 256, 3 * 256, { carrier = carrier })
  return w, t
end

local function tint_draws()
  return world_draws("skin_tint")
end

describe("G5 carrier flash and Clock tint (derived tints)", function()
  it(
    "a carrier draws its tint sprite instead of the enemy sprite, red then white (full)",
    function()
      local w, t = carrier_world(true)
      local st = G.state(w)
      local ramps = {}
      for tick = 0, 47 do
        w.tick = tick
        G.draw(stub, st)
        local d = tint_draws()
        assert.are.equal(1, #d)
        assert.are.equal("sentinel", d[1].sprite.name)
        assert.are.equal("enemy", d[1].sprite.variant)
        assert.are.equal(pfx.carrier_ramp(tick, "full"), d[1].sprite.tint)
        assert.are.equal(t.facing, d[1].sprite.dir)
        assert.are.equal(4, d[1].n)
        assert.are.same({ 1, 1, 1, 1 }, d[1].color)
        ramps[d[1].sprite.tint] = true
        -- the plain enemy sprite is not drawn at the same time
        local plain = 0
        for _, u in ipairs(world_draws("units")) do
          if u.x == d[1].x and u.y == d[1].y then
            plain = plain + 1
          end
        end
        assert.are.equal(0, plain)
      end
      assert.is_true(ramps.red and ramps.white)
    end
  )

  it("reduced shows red and crimson, never white; off a steady red", function()
    for mode, want in pairs({ reduced = { red = true, crimson = true }, off = { red = true } }) do
      local w = carrier_world(true)
      local st = G.state(w, { flash = mode })
      local seen = {}
      for tick = 0, 47 do
        w.tick = tick
        G.draw(stub, st)
        seen[tint_draws()[1].sprite.tint] = true
      end
      assert.are.same(want, seen, mode)
    end
  end)

  it("a plain enemy is untinted, until the Clock runs; then ice; a carrier stays red", function()
    local w = open_world(1)
    local e1 = G.enemy(w, "fast", 8 * 256, 3 * 256)
    local e2 = G.enemy(w, "basic", 3 * 256, 3 * 256, { carrier = true })
    local st = G.state(w)
    G.draw(stub, st)
    assert.are.equal(1, #tint_draws()) -- only the carrier
    w.prog.clock = 300
    G.draw(stub, st)
    local by = {}
    for _, d in ipairs(tint_draws()) do
      by[d.sprite.name] = d.sprite.tint
    end
    assert.are.equal("ice", by.wasp)
    assert.are.equal("red", by.sentinel) -- tick 0: the carrier's red phase
    w.prog.clock = 0
    G.draw(stub, st)
    assert.are.equal(1, #tint_draws())
    local _ = { e1, e2 }
  end)

  it("keeps the track animation: the tint frame is the live track frame", function()
    local w, t = carrier_world(true)
    local st = G.state(w)
    local anim = require("src.render.anim")
    local want = anim.track_frame(st.pres.anim, t.id, 3)
    G.draw(stub, st)
    assert.are.equal(want, tint_draws()[1].sprite.frame)
  end)

  it("the Clock tint is a sprite of its own for every armor stage too", function()
    local w = open_world(1)
    local t = G.enemy(w, "armor", 8 * 256, 3 * 256)
    w.prog.clock = 10
    local st = G.state(w)
    for hp = 4, 1, -1 do
      t.hp = hp
      G.draw(stub, st)
      local d = tint_draws()[1]
      assert.are.equal("bastion", d.sprite.name)
      assert.are.equal("s" .. hp, d.sprite.variant)
      assert.are.equal("ice", d.sprite.tint)
    end
  end)

  it("under the forest: still below the canopy, and no light or emissive stamp", function()
    local w, t = carrier_world(true)
    local x0, y0 = layout.px(t.x, 24), layout.px(t.y, 24)
    G.fill(w, x0, y0, x0 + 24, y0 + 24, FOREST)
    local st = G.state(w, { post = lit_settings() })
    G.draw(stub, st)
    local canopy = assert(canopy_index(st))
    assert.is_true(assert(sprite_index("skin_tint", "sentinel")) < canopy)
    local l, e = sources()
    assert.is_nil(l.carrier)
    assert.is_nil(e.carrier)
    -- the same carrier on open ground does emit (the scenario is not vacuous)
    local w2 = carrier_world(true)
    G.draw(stub, G.state(w2, { post = lit_settings() }))
    l, e = sources()
    assert.are.equal(1, l.carrier)
    assert.are.equal(1, e.carrier)
  end)

  it(
    "emits no carrier light with flash off (the tint carries the cue), reduced halves it",
    function()
      local w = carrier_world(true)
      G.draw(stub, G.state(w, { post = lit_settings(), flash = "off" }))
      local l = sources()
      assert.is_nil(l.carrier)
      local w2 = carrier_world(true)
      G.draw(stub, G.state(w2, { post = lit_settings(), flash = "reduced" }))
      l = sources()
      assert.are.equal(1, l.carrier)
    end
  )

  it("a hit flash outranks the tint (it is transient)", function()
    local w, t = carrier_world(true)
    local st = G.state(w)
    st.pres.fx.hitflash[t.id] = 4
    G.draw(stub, st)
    assert.are.equal(0, #tint_draws())
    assert.are.equal(1, #world_draws("skin_flash"))
  end)

  it("a rules-1 world has no tint images and draws exactly what it drew", function()
    local w = G.world({ players = 1, rules = 1 })
    G.enemy(w, "basic", 8 * 256, 3 * 256)
    G.draw(stub, G.state(w))
    assert.are.equal(0, #tint_draws())
  end)
end)

describe("G5 grenade flash", function()
  local function flash_draws()
    return world_draws("grenade_flash")
  end

  local function run(mode)
    local w = open_world(1)
    local st = G.state(w, { flash = mode })
    local looks = {}
    for tick = 1, 10 do
      w.tick = tick
      local events = {}
      if tick == 2 then
        events[1] = {
          type = "tank_destroyed",
          tank = 9,
          archetype = "basic",
          x = 1000,
          y = 1000,
          by_kind = "powerup",
          by_slot = 1,
          cause = "grenade",
          roster = 1,
        }
      end
      presentation.update(st.pres, events, w)
      G.draw(stub, st)
      local d = flash_draws()
      looks[tick] = d[1] and d[1].sprite.name or "-"
      assert.is_true(#d <= 1)
    end
    return looks
  end

  it("full: one field-wide flash of at most 6 ticks, 50 % then 25 %", function()
    local looks = run("full")
    local n = 0
    for tick = 1, 10 do
      if looks[tick] ~= "-" then
        n = n + 1
      end
    end
    assert.are.equal("-", looks[1])
    assert.are.equal("half", looks[2])
    assert.are.equal("-", looks[8])
    assert.is_true(n <= 6 and n >= 1)
  end)

  it("reduced is dimmer (a 25 % steel5 dither, shorter), off draws none", function()
    local looks = run("reduced")
    assert.are.equal("dim", looks[2])
    local off = run("off")
    for tick = 1, 10 do
      assert.are.equal("-", off[tick])
    end
  end)

  it("covers the battlefield, at integer pixels, no scale", function()
    local w = open_world(1)
    local st = G.state(w)
    presentation.update(st.pres, {
      {
        type = "tank_destroyed",
        tank = 9,
        archetype = "basic",
        x = 0,
        y = 0,
        cause = "grenade",
        by_kind = "powerup",
      },
    }, w)
    G.draw(stub, st)
    local d = flash_draws()[1]
    assert.are.equal(G.FX0, d.x)
    assert.are.equal(G.FY0, d.y)
    assert.are.equal(4, d.n)
    assert.are.same({ 1, 1, 1, 1 }, d.color)
    assert.are.equal(pres.FIELD_PX, d.quad.w)
  end)

  it("a bullet kill does not flash the field", function()
    local w = open_world(1)
    local st = G.state(w)
    presentation.update(st.pres, {
      {
        type = "tank_destroyed",
        tank = 9,
        archetype = "basic",
        x = 0,
        y = 0,
        hit_x = 0,
        hit_y = 0,
      },
    }, w)
    assert.are.equal(0, st.pres.grenade_left)
  end)

  it("the per-enemy explosion of a grenade kill plays (no hit point needed)", function()
    local w = open_world(1)
    local st = G.state(w)
    presentation.update(st.pres, {
      {
        type = "tank_destroyed",
        tank = 9,
        archetype = "basic",
        x = 1000,
        y = 1000,
        cause = "grenade",
        by_kind = "powerup",
        by_slot = 1,
      },
    }, w)
    local fireballs = 0
    for _, p in ipairs(st.pres.fx.pool) do
      if p.on and p.sprite == "fireball" then
        fireballs = fireballs + 1
      end
    end
    assert.are.equal(1, fireballs)
  end)
end)

describe("G5 presentation never writes the world", function()
  it("drawing and updating leave a rules-2 world and its events untouched", function()
    local w = open_world(2)
    powerups.place(w, "star", 6 * 256, 6 * 256)
    G.enemy(w, "armor", 8 * 256, 3 * 256, { carrier = true })
    w.prog.clock = 100
    w.prog.shovel.left = 100
    local ser = require("src.core.serialize")
    local function snap()
      return ser.encode({ prog = w.prog, tanks = w.tanks, cells = w.cells, tick = w.tick })
    end
    local before = snap()
    local st = G.state(w)
    presentation.update(st.pres, {
      { type = "tank_destroyed", tank = 9, archetype = "basic", x = 0, y = 0, cause = "grenade" },
    }, w)
    G.draw(stub, st)
    assert.are.equal(before, snap())
  end)

  it("lights.collect is pure over its query", function()
    local w = open_world(1)
    local ls = lights.new()
    local q = {
      cells = w.cells,
      fx0 = G.FX0,
      fy0 = G.FY0,
      bullets = {},
      decor = {},
      tick = 0,
      flash = "full",
      preset = lighting.presets.balanced,
      sources = lighting.sources,
      bloom = true,
      tanks = { { x = 200, y = 100, size = 24, kind = "enemy", carrier = true } },
      powerup = { x = 300, y = 100, w = 20, h = 20, frame = 2 },
    }
    lights.collect(ls, q)
    assert.are.equal(2, ls.n)
    assert.are.equal(2, ls.ne)
  end)
end)
