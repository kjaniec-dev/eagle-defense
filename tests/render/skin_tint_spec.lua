-- The G5 tint images (src/render/skin_flash.lua get_tint; G5_PLAN §8.4):
-- derived at run time from the frozen units atlas with the carrier and
-- Clock ramps. Proves they are palette-pure, keep the outline and the
-- silhouette, keep every track frame, and that the reduced carrier ramps
-- contain no white (ART_DIRECTION §2.6).

local gfx_stub = require("tests.render.gfx_stub")
local skin_flash = require("src.render.skin_flash")
local atlas = require("src.render.atlas")
local palette = require("src.render.palette")
local fs = require("tools.lib.fs")
local arena_view = require("src.render.arena_view")

local stub, restore
before_each(function()
  stub, restore = gfx_stub.install()
end)
after_each(function()
  restore()
end)

local function pal()
  return palette.get(function(path)
    return fs.read(path)
  end)
end

local function name_of(r, g, b)
  local p = pal()
  for _, n in ipairs(p.names) do
    local c = p.rgb[n]
    if
      c[1] == math.floor(r * 255 + 0.5)
      and c[2] == math.floor(g * 255 + 0.5)
      and c[3] == math.floor(b * 255 + 0.5)
    then
      return n
    end
  end
end

describe("skin_flash tints: ramps", function()
  it("keeps the hit flash derivation byte for byte (classify + apply == derive)", function()
    local get = function(x, y)
      return (x * 40) % 256, (y * 30) % 256, 90, (x + y) % 3 == 0 and 0 or 255
    end
    local p = pal()
    -- the arbitrary texels above are not palette colours: use palette ones
    local names = { "void", "ink", "steel2", "steel4", "steel5", "white" }
    local function palget(x, y)
      local c = p.rgb[names[(x + y) % #names + 1]]
      return c[1], c[2], c[3], (x * y) % 5 == 0 and 0 or 255
    end
    for frame = 1, 2 do
      local a = skin_flash.derive(palget, 6, 6, p, frame)
      local n, b = skin_flash.classify(palget, 6, 6, p)
      assert.are.same(a, skin_flash.apply(n, b, skin_flash.RAMPS[frame]))
    end
    local _ = get
  end)

  it("every tint ramp names palette colours only", function()
    local p = pal()
    for _, name in ipairs(skin_flash.TINT_ORDER) do
      local ramp = skin_flash.TINT_RAMPS[name]
      assert.are.equal(3, #ramp)
      for _, c in ipairs(ramp) do
        assert.is_truthy(p.rgb[c], name .. ": " .. c)
      end
    end
  end)

  it("the reduced carrier ramps (red, crimson) hold no white and no full-bright tone", function()
    for _, name in ipairs({ "red", "crimson" }) do
      for _, c in ipairs(skin_flash.TINT_RAMPS[name]) do
        assert.are_not.equal("white", c)
        assert.are_not.equal("steel5", c)
      end
    end
  end)

  it("the Clock ramp is ice and steel tones", function()
    assert.are.same({ "steel3", "ice2", "ice3" }, skin_flash.TINT_RAMPS.ice)
  end)
end)

describe("skin_flash tints: derived images", function()
  local function source_alpha(name, variant, dir, frame)
    local s = atlas.sprite(name)
    local r = s.rects[variant][dir][frame]
    local data = rawget(_G, "love").image.newImageData(atlas.get().meta.image)
    local out = {}
    for y = 0, s.h - 1 do
      for x = 0, s.w - 1 do
        local _, _, _, a = data:getPixel(r[1] + x, r[2] + y)
        out[y * s.w + x + 1] = a ~= 0
      end
    end
    return out, s
  end

  for _, case in ipairs({
    { "sentinel", "enemy" },
    { "wasp", "enemy" },
    { "hammer", "enemy" },
    { "bastion", "s4" },
    { "bastion", "s1" },
  }) do
    it(
      case[1] .. "/" .. case[2] .. ": every direction x ramp x track frame, palette-pure",
      function()
        local e = skin_flash.get_tint(case[1], case[2])
        local s = atlas.sprite(case[1])
        assert.are.equal(s.frames, e.frames)
        local data = e.image.data
        for _, dir in ipairs(skin_flash.DIRS) do
          for ri, ramp_name in ipairs(skin_flash.TINT_ORDER) do
            local allowed = { void = true, ink = true }
            for _, c in ipairs(skin_flash.TINT_RAMPS[ramp_name]) do
              allowed[c] = true
            end
            for f = 1, s.frames do
              assert.is_truthy(e.quads[dir .. "/" .. ramp_name .. "/" .. f])
              local alpha = source_alpha(case[1], case[2], dir, f)
              local ox = skin_flash.tint_slot(dir, ri, f, s.frames) * s.w
              local opaque = 0
              for y = 0, s.h - 1 do
                for x = 0, s.w - 1 do
                  local r, g, b, a = data:getPixel(ox + x, y)
                  assert.are.equal(alpha[y * s.w + x + 1], a ~= 0, "silhouette")
                  if a ~= 0 then
                    opaque = opaque + 1
                    local n = name_of(r, g, b)
                    assert.is_truthy(n, "off-palette texel")
                    assert.is_true(allowed[n], ("%s: %s not in the ramp"):format(ramp_name, n))
                  end
                end
              end
              assert.is_true(opaque > 100)
            end
          end
        end
      end
    )
  end

  it("the red ramp shows a visible red body and keeps the outline", function()
    local e = skin_flash.get_tint("sentinel", "enemy")
    local data = e.image.data
    local s = atlas.sprite("sentinel")
    local ox = skin_flash.tint_slot("up", 1, 1, s.frames) * s.w
    local counts = {}
    for y = 0, s.h - 1 do
      for x = 0, s.w - 1 do
        local r, g, b, a = data:getPixel(ox + x, y)
        if a ~= 0 then
          local n = name_of(r, g, b)
          counts[n] = (counts[n] or 0) + 1
        end
      end
    end
    assert.is_true((counts.red or 0) > 20)
    assert.is_true((counts.void or 0) + (counts.ink or 0) > 20)
  end)

  it(
    "describe() decodes a tint quad (atlas skin_tint) and is cached per sprite and variant",
    function()
      local img, q = skin_flash.tint_quad("wasp", "enemy", "left", "ice", 2)
      assert.are.same({
        atlas = "skin_tint",
        name = "wasp",
        variant = "enemy",
        dir = "left",
        tint = "ice",
        frame = 2,
      }, skin_flash.describe(img, q))
      assert.are.equal(skin_flash.get_tint("wasp", "enemy"), skin_flash.get_tint("wasp", "enemy"))
      assert.has_error(function()
        skin_flash.tint_quad("wasp", "enemy", "left", "plaid", 1)
      end)
    end
  )

  it(
    "a stage frame builds every enemy tint up front, so texture memory never changes in play",
    function()
      local G = require("tests.render.g5_helpers")
      local w = G.world({ players = 1 })
      local st = G.state(w)
      G.draw(stub, st)
      local count = #stub.images
      -- a carrier appears and the Clock runs: no new image is created
      G.enemy(w, "armor", 8 * 256, 3 * 256, { carrier = true })
      w.prog.clock = 100
      G.draw(stub, st)
      G.draw(stub, st)
      assert.are.equal(count, #stub.images)
      local _ = arena_view
    end
  )
end)
