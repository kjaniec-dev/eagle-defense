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
    local world = require("src.render.arena_view").world_canvas
    stub.love.graphics.setColor = function(r, g, b, a)
      -- colours drawn on the screen or world canvas; the R3 post canvases
      -- (shade, light, emissive) hold data values, not drawn colours
      local c = stub.love.graphics.getCanvas()
      if c == nil or c == world() then
        colors[#colors + 1] = { r, g, b, a }
      end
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

-- R2-05 / R2-06: text tiers and contrast, the environment label and the
-- dummy hit rate. The HUD is drawn through the real arena state and
-- arena_view; screen-canvas rectangles are rasterised into a palette-name
-- buffer (a canvas blit marks the whole screen unknown), and every text
-- draw is recorded with its role and the colours under its glyph box.
describe("ui.hud text (R2-05, R2-06)", function()
  local artrules = require("tools.lib.artrules")
  local text = require("src.ui.text")
  local stub, restore, pal, name_of
  local W, H = 640, 360

  before_each(function()
    stub, restore = gfx_stub.install()
    pal = palette.get(function(path)
      return fs.read(path)
    end)
    name_of = {}
    for _, name in ipairs(pal.names) do
      local c = pal.rgb[name]
      name_of[c[1] .. "," .. c[2] .. "," .. c[3]] = name
    end
  end)
  after_each(function()
    restore()
  end)

  local function lum(name)
    local c = assert(pal.rgb[name], name)
    return artrules.luminance({ r = c[1], g = c[2], b = c[3] })
  end

  -- Draws one frame of `st` (after one tick unless `no_tick`) and returns
  -- the production HUD's text draws
  -- { s, x, y, face, color, role, bg = { colour name -> true } }.
  local function draw_texts(st, arena, no_tick)
    if not no_tick then
      st:tick(args.smoke_frame(1, arena))
    end
    stub.clear()
    local lg = stub.love.graphics
    local buf = {}
    local function fill(x, y, w, h, name)
      for py = math.max(0, y), math.min(H, y + h) - 1 do
        for px = math.max(0, x), math.min(W, x + w) - 1 do
          buf[py * W + px] = name
        end
      end
    end
    local rectangle, draw, text_draw = lg.rectangle, lg.draw, text.draw
    lg.rectangle = function(mode, x, y, w, h)
      if mode == "fill" and lg.getCanvas() == nil then
        local r, g, b = lg.getColor()
        local key = math.floor(r * 255 + 0.5)
          .. ","
          .. math.floor(g * 255 + 0.5)
          .. ","
          .. math.floor(b * 255 + 0.5)
        fill(x, y, w, h, name_of[key] or "off-palette")
      end
      return rectangle(mode, x, y, w, h)
    end
    lg.draw = function(d, ...)
      if d.type == "Canvas" and lg.getCanvas() == nil then
        fill(0, 0, W, H, "unknown")
      end
      return draw(d, ...)
    end
    local texts = {}
    text.draw = function(g, s, x, y, face, color, opts)
      local bg = {}
      for py = y, y + text.FACES[face].h - 1 do
        for px = x, x + text.width(s, face) - 1 do
          bg[buf[py * W + px] or "unknown"] = true
        end
      end
      texts[#texts + 1] = {
        s = s,
        x = x,
        y = y,
        face = face,
        color = color,
        role = opts and opts.role,
        bg = bg,
      }
      return text_draw(g, s, x, y, face, color, opts)
    end
    local ok, err = pcall(st.draw, st)
    lg.rectangle, lg.draw, text.draw = rectangle, draw, text_draw
    assert(ok, err)
    -- the production HUD only: the debug strip (under the field) and the
    -- F5 editor are separate debug layers
    local hud_texts = {}
    for _, t in ipairs(texts) do
      if not (t.x >= 164 and t.x < 476 and t.y >= 336) then
        hud_texts[#hud_texts + 1] = t
      end
    end
    return hud_texts
  end

  local function drawn(texts, s)
    for _, t in ipairs(texts) do
      if t.s == s then
        return t
      end
    end
  end

  -- Asserts the R2-05 rules over one frame's text; returns the label rows
  -- { string, colour, background, ratio }.
  local function check_tiers(texts)
    local MIN = 4.5
    local max_label, min_value, rows = 0, math.huge, {}
    for _, t in ipairs(texts) do
      assert.is_truthy(
        t.role == "label" or t.role == "value" or t.role == "decor",
        "text without a role: " .. t.s
      )
      if t.role == "label" then
        for bg in pairs(t.bg) do
          assert.is_truthy(pal.rgb[bg], ("%q drawn over %s"):format(t.s, bg))
          local c = artrules.contrast(lum(t.color), lum(bg))
          rows[#rows + 1] = { t.s, t.color, bg, c }
          assert.is_true(
            c >= MIN,
            ("secondary label %q: %s on %s is %.2f : 1 (min %.1f)"):format(t.s, t.color, bg, c, MIN)
          )
        end
        max_label = math.max(max_label, lum(t.color))
      elseif t.role == "value" then
        min_value = math.min(min_value, lum(t.color))
      end
    end
    assert.is_true(#rows > 20, "too few secondary labels recorded")
    assert.is_true(
      min_value > max_label,
      ("primary values must stay brighter: min value L %.3f, max label L %.3f"):format(
        min_value,
        max_label
      )
    )
    return rows
  end

  it("secondary labels reach 4.5 : 1 on their actual background; values stay brighter", function()
    local seen = {}
    for _, case in ipairs({
      { arena = "g1_arena" },
      { arena = "g2_terrain" },
      { arena = "g2_terrain", hud_preview = true },
    }) do
      for _, r in ipairs(check_tiers(draw_texts(new_state(case), case.arena))) do
        local key = r[2] .. " on " .. r[3]
        seen[key] = math.min(seen[key] or math.huge, r[4])
      end
    end
    local keys = {}
    for k in pairs(seen) do
      keys[#keys + 1] = k
    end
    table.sort(keys)
    for _, k in ipairs(keys) do
      print(("hud: secondary label %-16s %.2f : 1"):format(k, seen[k]))
    end
  end)

  it("keeps the tiers with every status colour (blocked, respawn)", function()
    local st = new_state({ arena = "g1_arena" })
    st:tick(args.smoke_frame(1, "g1_arena"))
    -- test-owned fixture state: P1 blocked, P2 waiting to respawn
    st.pres.fx.blocked[st.world.tanks[1].id] = true
    st.world.tanks[2].present = false
    local texts = draw_texts(st, "g1_arena", true)
    assert.are.equal("orange", drawn(texts, "BLOCKED").color)
    assert.are.equal("foam", drawn(texts, "RESPAWN").color)
    check_tiers(texts)
  end)

  it("names the G1 arena's environment from its terrain, not as brick", function()
    local g1 = new_state({ arena = "g1_arena" })
    assert.are.equal("BLOCK YARD", hud.environment(g1.pres.terrain_at_load))
    local texts = draw_texts(g1, "g1_arena")
    assert.are.equal("label", drawn(texts, "BLOCK YARD").role)
    assert.is_nil(drawn(texts, "CLASSIC BRICK"))
    local g2 = new_state({ arena = "g2_terrain" })
    assert.are.equal("CLASSIC BRICK", hud.environment(g2.pres.terrain_at_load))
    texts = draw_texts(g2, "g2_terrain")
    assert.is_truthy(drawn(texts, "CLASSIC BRICK"))
    assert.is_nil(drawn(texts, "BLOCK YARD"))
  end)

  it("names a stage's environment from its metadata, else from the terrain", function()
    local census = { brick = 1 }
    assert.are.equal("CLASSIC BRICK", hud.environment_label("classic", census))
    assert.are.equal("COUNTRYSIDE", hud.environment_label("countryside", census))
    assert.are.equal("INDUSTRIAL", hud.environment_label("industrial", census))
    assert.are.equal("WINTER", hud.environment_label("winter", census))
    assert.are.equal("STRONGHOLD", hud.environment_label("stronghold", census))
    assert.are.equal("BLOCK YARD", hud.environment_label(nil, { block = 1 }))
  end)

  it("draws the environment on the stage plate and marks an override on the strip", function()
    local function words(st)
      local out = {}
      for _, t in ipairs(draw_texts(st, "g2_terrain")) do
        out[#out + 1] = t.s
      end
      return "\n" .. table.concat(out, "\n") .. "\n"
    end
    -- the debug strip is not part of the production HUD draw_texts returns
    local function strip(st)
      local out, real = {}, text.draw
      text.draw = function(g, str, ...)
        out[#out + 1] = str
        return real(g, str, ...)
      end
      local ok, err = pcall(st.draw, st)
      text.draw = real
      assert(ok, err)
      return table.concat(out, "\n")
    end
    local ctx = { read_stage = levels.read_stage, players = 1, rules = 3, stage = 1 }
    local plain = new_state(ctx)
    assert.is_truthy(words(plain):find("\nCLASSIC BRICK\n", 1, true))
    assert.is_nil(strip(plain):find("ENV ", 1, true))
    ctx.env = "stronghold"
    local themed = new_state(ctx)
    assert.is_truthy(words(themed):find("\nSTRONGHOLD\n", 1, true))
    assert.is_truthy(strip(themed):find("ENV STRONGHOLD*", 1, true))
  end)

  it("derives the environment from the terrain at load; destruction cannot change it", function()
    assert.are.equal("CLASSIC BRICK", hud.environment({ block = 4, ice = 1 }))
    assert.are.equal("CLASSIC BRICK", hud.environment({ brick = 1 }))
    assert.are.equal("BLOCK YARD", hud.environment({ empty = 10, block = 4, brick = 0 }))
    assert.are.equal("OPEN GROUND", hud.environment({ empty = 10 }))
    local st = new_state({ arena = "g2_terrain" })
    st:tick(args.smoke_frame(1, "g2_terrain"))
    -- test-owned fixture state: every cell cleared after the load
    local cleared = {}
    for i = 1, #st.world.cells do
      cleared[i] = 0
    end
    st.world.cells = cleared
    assert.is_truthy(drawn(draw_texts(st, "g2_terrain", true), "CLASSIC BRICK"))
  end)

  it("names the accuracy row for dummy hits; rate = dummy hits / shots", function()
    assert.are.equal("DUMMY HIT %", hud.ACCURACY_LABEL)
    assert.are.equal(0, hud.accuracy(0, 0))
    assert.are.equal(0, hud.accuracy(0, 3)) -- no shots: 0, never a division
    assert.are.equal(0, hud.accuracy(4, 0))
    assert.are.equal(50, hud.accuracy(2, 1))
    assert.are.equal(33, hud.accuracy(3, 1))
    assert.are.equal(67, hud.accuracy(3, 2)) -- rounded half up
    assert.are.equal(100, hud.accuracy(1, 1))
    assert.are.equal(100, hud.accuracy(1, 2)) -- clamped
    -- the drawn row next to the DUMMY HITS counter it divides
    local st = new_state({ arena = "g1_arena" })
    local texts = draw_texts(st, "g1_arena")
    assert.is_truthy(drawn(texts, "DUMMY HITS"))
    assert.are.equal("label", drawn(texts, "DUMMY HIT %").role)
    assert.is_nil(drawn(texts, "ACCURACY"))
    assert.is_truthy(drawn(texts, "0%"))
    -- the value comes from the presentation stats (dummy hits / shots)
    local s = st.pres.stats[st.world.tanks[1].id]
    s.shots, s.hits = 4, 3
    texts = draw_texts(st, "g1_arena", true)
    assert.are.equal("value", drawn(texts, "75%").role)
    -- the label stays clear of the bar well (panel x + 66)
    local row = drawn(texts, "DUMMY HIT %")
    assert.is_true(row.x + text.width(row.s, "small") < hud.PANELS[1].x + 66)
  end)
end)
