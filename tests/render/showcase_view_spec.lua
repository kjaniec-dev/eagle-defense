-- G3 showcase presentation (G3 plan §8.3, §8.4, §18.14): the enemy
-- archetype skins on the target dummies, the HQ emblem decor over the X
-- block, and the skins' hit flashes derived at run time from the frozen
-- units atlas. The real arena app state runs the showcase smoke script and
-- golden and draws through the recording love.graphics stub; the drawn
-- sprites are decoded back to atlas entries.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local levels = require("tools.lib.levels")
local artbuild = require("tools.lib.artbuild")
local args = require("src.app.args")
local arena_state = require("src.app.states.arena")
local replay = require("src.sim.replay")
local terrain = require("src.sim.terrain")
local layout = require("src.render.layout")
local pres = require("config.presentation")
local presentation = require("src.render.presentation")
local palette = require("src.render.palette")
local gfx_stub = require("tests.render.gfx_stub")
local fx = require("src.render.fx")
local arena_view = require("src.render.arena_view")
local skin_flash = require("src.render.skin_flash")

local ARENA = "g3_showcase"
local EXPECTED_SKINS = {
  [3] = { "sentinel", "enemy" },
  [4] = { "wasp", "enemy" },
  [5] = { "hammer", "enemy" },
  [6] = { "bastion", "s4" },
}

local function new_state(arena, flash)
  local ctx = {
    arena = arena,
    flash = flash,
    read_level = levels.read_arena,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

-- Runs the layer painters of one frame up to (not including) the post blit,
-- recording which layer each draw call came from.
local function paint(st, stub)
  stub.clear()
  local d = arena_view.context(st)
  d.lg.setCanvas(arena_view.world_canvas())
  local layer_of = {}
  for _, name in ipairs(layout.LAYERS) do
    if name == "post" then
      break
    end
    local from = #stub.calls + 1
    d.lg.setColor(1, 1, 1, 1)
    arena_view.PAINTERS[name](d)
    for i = from, #stub.calls do
      layer_of[i] = name
    end
  end
  local draws = {}
  for i, c in ipairs(stub.calls) do
    if c.name == "draw" and type(c.args[1]) == "table" and c.args[1].type == "Image" then
      draws[#draws + 1] = {
        layer = layer_of[i],
        sprite = stub.sprite_of(c.args[2], c.args[1]),
        x = c.args[3],
        y = c.args[4],
        n = c.n,
        color = c.color,
      }
    end
  end
  return draws, d.view
end

local function units_at(draws, layer, x, y)
  local out = {}
  for _, dr in ipairs(draws) do
    if dr.layer == layer and dr.x == x and dr.y == y then
      out[#out + 1] = dr
    end
  end
  return out
end

describe("showcase presentation data", function()
  -- G4_PLAN §15.4: the fresh Bastion stage is s4 (G3 drew s1 by mistake).
  it("skins target dummies 1-4 as Sentinel, Wasp, Hammer, Bastion (fresh s4 only)", function()
    local st = new_state(ARENA)
    local got = {}
    for id, s in pairs(st.pres.skins) do
      got[id] = { s.sprite, s.variant }
    end
    assert.are.same(EXPECTED_SKINS, got)
    for id in pairs(got) do
      assert.are.equal("target", st.world.tanks[id].kind)
    end
    -- every configured skin exists in the frozen units atlas; a showcase
    -- Bastion never shows an armor hit stage (s3-s1): dummies have no HP
    local units = assert(serialize.decode(assert(fs.read("assets/sprites/units.lua"))))
    for _, list in pairs(pres.SKINS) do
      for _, s in ipairs(list) do
        assert.is_table(units.sprites[s.sprite].rects[s.variant], s.sprite .. "/" .. s.variant)
        if s.sprite == "bastion" then
          assert.are.equal("s4", s.variant)
        end
      end
    end
  end)

  it("skins nothing in the G1 and G2 arenas", function()
    for _, arena in ipairs({ "g1_arena", "g2_terrain" }) do
      local st = new_state(arena)
      assert.are.same({}, st.pres.skins)
      assert.are.same({}, st.pres.decor)
    end
  end)

  it("refuses a skin on a turret and more skins than dummies", function()
    local w = {
      arena_name = "x",
      tanks = {
        { id = 1, kind = "player" },
        { id = 2, kind = "player" },
        { id = 3, kind = "turret" },
      },
    }
    assert.has_error(function()
      presentation.skins_for(w, { x = { { sprite = "wasp", variant = "enemy" } } })
    end)
    w.tanks[3].kind = "target"
    assert.has_error(function()
      presentation.skins_for(w, {
        x = { { sprite = "wasp", variant = "enemy" }, { sprite = "hammer", variant = "enemy" } },
      })
    end)
    local ok = presentation.skins_for(w, { x = { { sprite = "wasp", variant = "enemy" } } })
    assert.are.same({ [3] = { sprite = "wasp", variant = "enemy" } }, ok)
  end)

  it("exposes the HQ decor in canvas pixels, exactly over the X block's box", function()
    local st = new_state(ARENA)
    assert.are.equal(1, #st.pres.decor)
    local dc = st.pres.decor[1]
    assert.are.same(
      { sprite = "hq", variant = "intact", x = 308, y = 312, w = 24, h = 24 },
      { sprite = dc.sprite, variant = dc.variant, x = dc.x, y = dc.y, w = dc.w, h = dc.h }
    )
    -- the box of the X cells in canvas pixels (layout.build)
    local view = layout.build(st.world, pres.TILE_PX, pres.FIELD_X, pres.FIELD_Y)
    local x0, y0, x1, y1 = math.huge, math.huge, -math.huge, -math.huge
    for _, c in ipairs(view.cells) do
      if c.code == terrain.CODE.block then
        x0, y0 = math.min(x0, c.x), math.min(y0, c.y)
        x1, y1 = math.max(x1, c.x + c.w), math.max(y1, c.y + c.h)
      end
    end
    assert.are.same({ dc.x, dc.y, dc.x + dc.w, dc.y + dc.h }, { x0, y0, x1, y1 })
  end)
end)

describe("showcase rendering", function()
  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  it(
    "draws each skin on its dummy, the Lancer on the players, the HQ in the tanks layer",
    function()
      local st = new_state(ARENA)
      -- the shader-off path draws the checkerboard shadows into the world
      -- (with lights on they go into the shade mask: the next test)
      st.post.lights = false
      for tick = 1, 120 do
        st:tick(args.smoke_frame(tick, ARENA))
        local draws, view = paint(st, stub)
        for _, dr in ipairs(draws) do
          assert.are.equal(4, dr.n)
          assert.are.same({ 1, 1, 1, 1 }, dr.color)
          assert.is_table(dr.sprite, "a draw outside the atlas rectangles")
        end
        for _, t in ipairs(view.tanks) do
          local here = units_at(draws, "tanks", t.x, t.y)
          assert.are.equal(1, #here, ("tick %d tank %d"):format(tick, t.id))
          local s = here[1].sprite
          local want = EXPECTED_SKINS[t.id]
          if t.kind == "player" then
            assert.are.same({ "units", "lancer" }, { s.atlas, s.name })
          elseif t.kind == "turret" then
            assert.are.same({ "units", "emplacement", "neutral", "left" }, {
              s.atlas,
              s.name,
              s.variant,
              s.dir,
            })
          else
            assert.are.same({ "units", want[1], want[2], "down" }, {
              s.atlas,
              s.name,
              s.variant,
              s.dir,
            })
            -- its drop shadow is the skin's silhouette, facing down
            local sh = units_at(draws, "shadows", t.x + 2, t.y + 2)
            assert.are.equal(1, #sh)
            assert.are.same(
              { "shadow_" .. want[1], "down" },
              { sh[1].sprite.name, sh[1].sprite.variant }
            )
          end
        end
        -- no skin sprite anywhere but on its own dummy
        for _, dr in ipairs(draws) do
          local n = dr.sprite.name
          if n == "sentinel" or n == "wasp" or n == "hammer" or n == "bastion" then
            local on = nil
            for _, t in ipairs(view.tanks) do
              if t.x == dr.x and t.y == dr.y then
                on = t
              end
            end
            assert.is_truthy(on)
            assert.are.equal(EXPECTED_SKINS[on.id][1], n)
          end
        end
        -- the HQ emblem: once, in the tanks layer, over the X block
        local hq = {}
        for _, dr in ipairs(draws) do
          if dr.sprite.name == "hq" then
            hq[#hq + 1] = dr
          end
        end
        assert.are.equal(1, #hq)
        assert.are.same(
          { "tanks", "units", "intact", 308, 312 },
          { hq[1].layer, hq[1].sprite.atlas, hq[1].sprite.variant, hq[1].x, hq[1].y }
        )
      end
    end
  )

  for _, mode in ipairs({ "full", "reduced", "off" }) do
    it("a hit skinned dummy flashes its derived silhouette (" .. mode .. ")", function()
      local r = assert(serialize.decode(assert(fs.read("tests/fixtures/replays/g3_showcase.lua"))))
      local st = new_state(ARENA, mode)
      st.player_level = r.player_level -- what F7 does: a restart at that level
      st:start()
      local want_frame =
        fx.hitflash_frame({ flash = mode, hitflash = { [0] = fx.HIT_FLASH_TICKS } }, 0)
      local flash_ticks, hit_dummies = 0, {}
      for _, code in ipairs(replay.expand(r.frames)) do
        st:tick(replay.decode_frame(code))
        local pending = false
        for id in pairs(EXPECTED_SKINS) do
          pending = pending or st.pres.fx.hitflash[id] ~= nil
        end
        if pending then
          local draws, view = paint(st, stub)
          for _, t in ipairs(view.tanks) do
            local skin = EXPECTED_SKINS[t.id]
            if skin then
              local here = units_at(draws, "tanks", t.x, t.y)
              assert.are.equal(1, #here)
              local s = here[1].sprite
              if fx.flashing(st.pres.fx, t.id) and want_frame then
                flash_ticks = flash_ticks + 1
                hit_dummies[t.id] = true
                assert.are.same(
                  { "skin_flash", "hitflash_" .. skin[1], "down", want_frame },
                  { s.atlas, s.name, s.variant, s.frame }
                )
              else
                -- flash off (or the blink's dark half): the skin itself
                assert.are.same({ "units", skin[1] }, { s.atlas, s.name })
              end
            end
          end
          -- the frozen fx atlas never gets a flash for a skin
          for _, dr in ipairs(draws) do
            if dr.sprite.atlas == "fx" then
              assert.is_falsy(
                dr.sprite.name:match("^hitflash_")
                  and dr.sprite.name ~= "hitflash_target"
                  and dr.sprite.name ~= "hitflash_emplacement"
              )
            end
          end
        end
      end
      if mode == "off" then
        assert.are.equal(0, flash_ticks)
      else
        assert.are.same({ [3] = true, [4] = true, [5] = true, [6] = true }, hit_dummies)
        assert.is_true(flash_ticks >= 4 * 8, "every hit blinks twice")
      end
    end)
  end
end)

describe("skin_flash derivation", function()
  local out = artbuild.build(fs.read)
  local pal = palette.decode(fs.read(palette.PATH))
  local units, fxa = out.atlases.units, out.atlases.fx

  local function getter(a, rect)
    return function(x, y)
      local v = a.grid.px[(rect[2] + y) * a.grid.w + rect[1] + x + 1]
      if v == 0 then
        return 0, 0, 0, 0
      end
      local c = out.palette.colors[v]
      return c.r, c.g, c.b, 255
    end
  end

  it("reproduces the committed target and emplacement flashes texel for texel", function()
    for _, pair in ipairs({ { "target", "neutral" }, { "emplacement", "neutral" } }) do
      local name, variant = pair[1], pair[2]
      local s = units.meta.sprites[name]
      local f = fxa.meta.sprites["hitflash_" .. name]
      for _, dir in ipairs(skin_flash.DIRS) do
        local src = s.rects[variant][s.dirs and dir or "up"][1]
        for frame = 1, 2 do
          local got = skin_flash.derive(getter(units, src), s.w, s.h, pal, frame)
          local want = getter(fxa, f.rects[dir].up[frame])
          for y = 0, s.h - 1 do
            for x = 0, s.w - 1 do
              local r, g, b, a = want(x, y)
              local v = got[y * s.w + x + 1]
              if a == 0 then
                assert.is_false(v, ("%s %s %d: %d,%d"):format(name, dir, frame, x, y))
              else
                assert.are.same(
                  { r, g, b },
                  pal.rgb[v],
                  ("%s %s %d: %d,%d"):format(name, dir, frame, x, y)
                )
              end
            end
          end
        end
      end
    end
  end)

  it("gives each skin a palette-only silhouette: outline kept, interior lifted", function()
    for _, skin in pairs(EXPECTED_SKINS) do
      local s = units.meta.sprites[skin[1]]
      for _, dir in ipairs(skin_flash.DIRS) do
        local get = getter(units, s.rects[skin[2]][dir][1])
        local full = skin_flash.derive(get, s.w, s.h, pal, 1)
        local reduced = skin_flash.derive(get, s.w, s.h, pal, 2)
        local lifted, outline = 0, 0
        for y = 0, s.h - 1 do
          for x = 0, s.w - 1 do
            local i = y * s.w + x + 1
            local _, _, _, a = get(x, y)
            assert.are.equal(a ~= 0, full[i] ~= false) -- same silhouette
            assert.are.equal(a ~= 0, reduced[i] ~= false)
            if full[i] then
              assert.is_table(pal.rgb[full[i]])
              if skin_flash.OUTLINE[full[i]] then
                outline = outline + 1
                assert.are.equal(full[i], reduced[i])
              else
                lifted = lifted + 1
                assert.is_truthy(full[i] == "white" or full[i] == "steel5")
                assert.is_truthy(reduced[i]:match("^steel[345]$"))
              end
            end
          end
        end
        assert.is_true(lifted > 100 and outline > 20, skin[1] .. " " .. dir)
      end
    end
  end)

  it("builds the runtime image from the units atlas pixels with exactly those texels", function()
    local stub, restore = gfx_stub.install()
    local ok, err = pcall(function()
      local e = skin_flash.get("wasp", "enemy")
      assert.are.equal(24 * 8, e.image.w)
      assert.are.same({ dpiscale = 1 }, e.image.settings)
      assert.are.same({ "nearest", "nearest" }, e.image.filter)
      local s = units.meta.sprites.wasp
      local data = e.image.data
      for _, dir in ipairs(skin_flash.DIRS) do
        for frame = 1, 2 do
          local px = skin_flash.derive(getter(units, s.rects.enemy[dir][1]), 24, 24, pal, frame)
          local ox = skin_flash.slot(dir, frame) * 24
          for y = 0, 23 do
            for x = 0, 23 do
              local r, g, b, a = data:getPixel(ox + x, y)
              local v = px[y * 24 + x + 1]
              if v then
                local c = pal.rgb[v]
                assert.are.same({ c[1], c[2], c[3], 1 }, {
                  math.floor(r * 255 + 0.5),
                  math.floor(g * 255 + 0.5),
                  math.floor(b * 255 + 0.5),
                  a,
                })
              else
                assert.are.equal(0, a)
              end
            end
          end
          local img, q = skin_flash.quad("wasp", "enemy", dir, frame)
          assert.are.equal(e.image, img)
          assert.are.same(
            { atlas = "skin_flash", name = "hitflash_wasp", variant = dir, frame = frame },
            stub.sprite_of(q, img)
          )
        end
      end
      -- cached: one image per skin
      assert.are.equal(e, skin_flash.get("wasp", "enemy"))
    end)
    restore()
    assert(ok, err)
  end)
end)

describe("showcase rendering, lit path (R3)", function()
  it("each skinned dummy casts its skin's shadow into the shade mask, never the world", function()
    local stub, restore = gfx_stub.install()
    local ok, err = pcall(function()
      local st = new_state(ARENA)
      assert.is_true(st.post.lights)
      st:tick(args.smoke_frame(1, ARENA))
      stub.clear()
      local lg = stub.love.graphics
      lg.setCanvas(nil)
      st:draw()
      local post = arena_view.post_state()
      assert.are.equal("composite", post.executed[#post.executed - 1])
      for id, want in pairs(EXPECTED_SKINS) do
        local _ = id
        assert.is_not_nil(post.shadow_masks["shadow_" .. want[1] .. "/down"], want[1])
      end
      local world = arena_view.world_canvas()
      for _, c in ipairs(stub.calls) do
        local img = c.args[1]
        if c.name == "draw" and type(img) == "table" and img.data then
          for _, mask in pairs(post.shadow_masks) do
            if img == mask then
              assert.are.equal(post.shade, c.canvas)
              assert.are_not.equal(world, c.canvas)
            end
          end
        end
      end
    end)
    restore()
    assert(ok, err)
  end)
end)
