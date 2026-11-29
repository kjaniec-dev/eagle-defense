-- Production HUD (G3_PLAN §9, G3-D4; C1 advisory empty-space metric).
-- Layout: every widget inside its panel and clear of the battlefield; the
-- largest empty rectangle in live play is measured and reported (advisory,
-- limit 40 x 40). Drawing through the recording stub: the HUD is drawn
-- after the post blit into the screen canvas, every colour it sets is an
-- exact palette colour, and preview widgets appear only in preview mode.

local hud = require("src.ui.hud")
local palette = require("src.render.palette")
local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local arena_state = require("src.app.states.arena")
local args = require("src.app.args")
local gfx_stub = require("tests.render.gfx_stub")

-- Largest empty axis-aligned rectangle (w, h) inside a w x h area not
-- covered by `boxes` (brute force on a 1 px grid; the panels are small).
local function largest_empty(W, H, boxes)
  local free = {}
  for y = 0, H - 1 do
    free[y] = {}
    for x = 0, W - 1 do
      free[y][x] = true
    end
  end
  for _, b in ipairs(boxes) do
    for y = b[3], b[3] + b[5] - 1 do
      for x = b[2], b[2] + b[4] - 1 do
        if free[y] then
          free[y][x] = false
        end
      end
    end
  end
  -- maximal rectangle by histogram; returns the rectangle with the largest
  -- min(w, h) (a 40 x 40 square must not fit)
  local heights, best_w, best_h = {}, 0, 0
  for x = 0, W - 1 do
    heights[x] = 0
  end
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      heights[x] = free[y][x] and heights[x] + 1 or 0
    end
    for x0 = 0, W - 1 do
      local h = math.huge
      for x1 = x0, W - 1 do
        h = math.min(h, heights[x1])
        if h == 0 then
          break
        end
        local w = x1 - x0 + 1
        if math.min(w, h) > math.min(best_w, best_h) then
          best_w, best_h = w, h
        end
      end
    end
  end
  return best_w, best_h
end

local function new_state(ctx_extra)
  local ctx = {
    arena = "g2_terrain",
    read_level = levels.read_arena,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  for k, v in pairs(ctx_extra or {}) do
    ctx[k] = v
  end
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

describe("ui.hud layout", function()
  it("keeps every widget inside its panel and the panels clear of the battlefield", function()
    for _, p in ipairs(hud.PANELS) do
      assert.is_true(p.x + p.w <= 164 - 3 or p.x >= 164 + 312 + 3) -- the field frame
      for _, list in ipairs({ hud.LIVE, hud.PREVIEW }) do
        for _, b in ipairs(list) do
          assert.is_true(b[2] >= 2 and b[3] >= 2, b[1])
          assert.is_true(b[2] + b[4] <= p.w - 2 and b[3] + b[5] <= p.h - 2, b[1])
        end
      end
    end
  end)

  it("leaves no empty area of 40 x 40 px or more in live play (advisory, C1)", function()
    local p = hud.PANELS[1]
    -- the inner panel area (inside the 2 px frame)
    local boxes = {}
    for _, b in ipairs(hud.LIVE) do
      boxes[#boxes + 1] = { b[1], b[2] - 2, b[3] - 2, b[4], b[5] }
    end
    local w, h = largest_empty(p.w - 4, p.h - 4, boxes)
    print(
      ("hud: largest empty rectangle in live play %d x %d px (advisory limit 40 x 40)"):format(w, h)
    )
    assert.is_true(math.min(w, h) < 40, ("empty %dx%d"):format(w, h))
  end)
end)

describe("ui.hud drawing", function()
  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  local function draw_once(st)
    st:tick(args.smoke_frame(1, "g2_terrain"))
    stub.clear()
    local colors = {}
    local set = stub.love.graphics.setColor
    stub.love.graphics.setColor = function(r, g, b, a)
      colors[#colors + 1] = { r, g, b, a }
      return set(r, g, b, a)
    end
    st:draw()
    stub.love.graphics.setColor = set
    return colors
  end

  it("draws after the post blit, in exact palette colours", function()
    local st = new_state()
    local colors = draw_once(st)
    local pal = palette.get(function(path)
      return fs.read(path)
    end)
    local ok = { ["1,1,1"] = true }
    for _, name in ipairs(pal.names) do
      local c = pal.rgb[name]
      ok[c[1] .. "," .. c[2] .. "," .. c[3]] = true
    end
    for _, c in ipairs(colors) do
      local key = math.floor(c[1] * 255 + 0.5)
        .. ","
        .. math.floor(c[2] * 255 + 0.5)
        .. ","
        .. math.floor(c[3] * 255 + 0.5)
      if key == "255,255,255" then
        key = "1,1,1"
      end
      assert.is_true(ok[key], "colour " .. key .. " is not a palette colour")
      assert.are.equal(1, c[4] or 1)
      -- exact n / 255 values (no rounding drift)
      for k = 1, 3 do
        assert.are.equal(c[k], math.floor(c[k] * 255 + 0.5) / 255)
      end
    end
    -- the screen canvas (nil in the stub) gets the blit before any UI glyph
    local blit_i, first_ui
    for i, call in ipairs(stub.calls) do
      local a1 = call.args[1]
      if a1.type == "Canvas" and call.canvas == nil then
        blit_i = blit_i or i
      elseif a1.type == "Image" and a1.path == "assets/sprites/ui.png" then
        first_ui = first_ui or i
        assert.is_nil(call.canvas, "HUD drawn into the world canvas")
      end
    end
    assert.is_truthy(blit_i and first_ui)
    assert.is_true(blit_i < first_ui)
  end)

  local function ui_sprites()
    local seen = {}
    for _, d in ipairs(stub.sprite_draws(nil, "ui")) do
      seen[d.sprite.name .. "/" .. d.sprite.variant] = (
        seen[d.sprite.name .. "/" .. d.sprite.variant] or 0
      ) + 1
    end
    return seen
  end

  it("hides the preview widgets in live play and labels them in preview mode", function()
    local live = new_state()
    draw_once(live)
    local s = ui_sprites()
    assert.is_nil(s["icon/life_p1"]) -- lives do not exist yet (G5)
    assert.is_nil(s["icon/life_p2"])
    local preview = new_state({ hud_preview = true })
    draw_once(preview)
    s = ui_sprites()
    assert.is_truthy(s["icon/life_p1"])
    assert.is_truthy(s["icon/life_p2"])
    -- "PREVIEW" tags: one per preview widget (3 per panel) -> 6 "V" glyphs
    -- of the small face at least
    assert.is_true((s["glyph_small/c86"] or 0) >= 6)
  end)

  it("the debug strip is separate: F9 hides it, the panels stay", function()
    local st = new_state()
    draw_once(st)
    local with = #stub.sprite_draws(nil, "ui")
    st:keypressed("f9")
    draw_once(st)
    local without = #stub.sprite_draws(nil, "ui")
    assert.is_true(without < with)
    assert.is_true(without > 100) -- the production HUD is still drawn
  end)

  it("F10 switches the flash control independently of everything else", function()
    local st = new_state()
    assert.are.equal("full", st.flash)
    st:keypressed("f10")
    assert.are.equal("reduced", st.flash)
    assert.are.equal("reduced", st.pres.fx.flash)
    local st2 = new_state({ flash = "reduced" })
    assert.are.equal("reduced", st2.pres.fx.flash)
  end)
end)
