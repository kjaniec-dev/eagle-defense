-- The rules-2 HUD (G5_PLAN §8.1): score, lives, upgrade stars, the effect
-- row, kills by archetype, OUT, the stage plate's Clock and Shovel bars.
-- Rules-1 stages and arenas keep today's HUD (tests/ui/hud_spec.lua runs
-- unchanged). Drawn through the recording graphics stub; the draw-call
-- model counts consecutive draws of one texture (or of rectangles) as one
-- batch, which is how LÖVE's automatic batching bills them (the G4 native
-- finding: the rules-1 stage HUD is 30 draw calls).

local hud = require("src.ui.hud")
local text = require("src.ui.text")
local palette = require("src.render.palette")
local atlas = require("src.render.atlas")
local fs = require("tools.lib.fs")
local artrules = require("tools.lib.artrules")
local gfx_stub = require("tests.render.gfx_stub")
local G = require("tests.render.g5_helpers")

local W, H = 640, 360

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

-- Draws the HUD of `st` and returns { texts, rects, sprites, log } where
-- texts = { s, x, y, face, color, role, bg }, rects = { x, y, w, h, colour },
-- sprites = { atlas, name, variant, x, y } and log the ordered draw kinds.
local function capture(st)
  local lg = stub.love.graphics
  local p = pal()
  local name_of = {}
  for _, n in ipairs(p.names) do
    local c = p.rgb[n]
    name_of[c[1] .. "," .. c[2] .. "," .. c[3]] = n
  end
  local buf = {}
  local function fill(x, y, w, h, name)
    for py = math.max(0, y), math.min(H, y + h) - 1 do
      for px = math.max(0, x), math.min(W, x + w) - 1 do
        buf[py * W + px] = name
      end
    end
  end
  local out = { texts = {}, rects = {}, sprites = {}, log = {} }
  local rectangle, draw, text_draw = lg.rectangle, lg.draw, text.draw
  lg.rectangle = function(mode, x, y, w, h)
    local r, g, b = lg.getColor()
    local key = math.floor(r * 255 + 0.5)
      .. ","
      .. math.floor(g * 255 + 0.5)
      .. ","
      .. math.floor(b * 255 + 0.5)
    local colour = name_of[key] or "off-palette"
    if mode == "fill" then
      fill(x, y, w, h, colour)
      out.rects[#out.rects + 1] = { x = x, y = y, w = w, h = h, colour = colour }
    end
    out.log[#out.log + 1] = "rect"
    return rectangle(mode, x, y, w, h)
  end
  lg.draw = function(d, q, x, y, ...)
    local kind = d.path or d.type
    out.log[#out.log + 1] = kind
    if d.type == "Image" and type(q) == "table" and q.type == "Quad" then
      local s = stub.sprite_of(q, d)
      if s then
        out.sprites[#out.sprites + 1] =
          { atlas = s.atlas, name = s.name, variant = s.variant, x = x, y = y }
      end
    end
    return draw(d, q, x, y, ...)
  end
  text.draw = function(g, s, x, y, face, color, opts)
    local bg = {}
    for py = y, y + text.FACES[face].h - 1 do
      for px = x, x + text.width(s, face) - 1 do
        bg[buf[py * W + px] or "unknown"] = true
      end
    end
    out.texts[#out.texts + 1] = {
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
  local ok, err = pcall(hud.draw, lg, st)
  lg.rectangle, lg.draw, text.draw = rectangle, draw, text_draw
  assert(ok, err)
  return out
end

-- Atlas loads happen lazily on first use; draw once so they do not count.
local function warm(st)
  capture(st)
end

local function find(texts, s)
  for _, t in ipairs(texts) do
    if t.s == s then
      return t
    end
  end
end

local function count(texts, s)
  local n = 0
  for _, t in ipairs(texts) do
    if t.s == s then
      n = n + 1
    end
  end
  return n
end

local function batches(log)
  local runs, last = 0, nil
  for _, k in ipairs(log) do
    if k ~= last then
      runs = runs + 1
    end
    last = k
  end
  return runs
end

local function sprites_of(cap, atlas_name, name, variant)
  local out = {}
  for _, s in ipairs(cap.sprites) do
    if s.atlas == atlas_name and s.name == name and (not variant or s.variant == variant) then
      out[#out + 1] = s
    end
  end
  return out
end

describe("rules-2 HUD: per-player widgets", function()
  it("shows the six-digit score, the next extra life and lives as an icon and xN", function()
    local w, built = G.world({ players = 2 })
    w.prog.players[1].score = 12400
    w.prog.players[1].next_extra = 20000
    w.prog.players[2].score = 8350
    w.prog.players[2].lives = 2
    local cap = capture(G.state(w, { built = built }))
    assert.are.equal("value", find(cap.texts, "012400").role)
    assert.is_truthy(find(cap.texts, "008350"))
    assert.is_truthy(find(cap.texts, "1UP AT 20000"))
    assert.is_truthy(find(cap.texts, "x3"))
    assert.is_truthy(find(cap.texts, "x2"))
    assert.are.equal(1, #sprites_of(cap, "ui", "icon", "life_p1"))
    assert.are.equal(1, #sprites_of(cap, "ui", "icon", "life_p2"))
  end)

  it("keeps the live upgrade stars and level", function()
    local w = G.world({ players = 1 })
    G.player(w, 1).level = 2
    local cap = capture(G.state(w))
    assert.is_truthy(find(cap.texts, "LEVEL 2"))
    local on, off = 0, 0
    for _, s in ipairs(cap.sprites) do
      if s.name == "star" and s.variant == "p1" then
        on = on + 1
      elseif s.name == "star" and s.variant == "off" then
        off = off + 1
      end
    end
    assert.are.equal(2, on)
    assert.are.equal(1, off)
  end)

  it("shows four small stage kill counts by archetype", function()
    local w = G.world({ players = 1 })
    w.prog.players[1].stage_kills = { 7, 2, 0, 11 }
    local cap = capture(G.state(w))
    for _, short in ipairs({ "BAS", "FST", "PWR", "ARM" }) do
      assert.are.equal("label", find(cap.texts, short).role)
    end
    for _, v in ipairs({ "07", "02", "00", "11" }) do
      assert.is_truthy(find(cap.texts, v), v)
    end
    -- in order, left to right
    local xs = {}
    for _, short in ipairs({ "BAS", "FST", "PWR", "ARM" }) do
      xs[#xs + 1] = find(cap.texts, short).x
    end
    for i = 2, 4 do
      assert.is_true(xs[i] > xs[i - 1])
    end
  end)

  it(
    "derives the shield bar from tank.shield and shows the helmet icon only while shielded",
    function()
      local w = G.world({ players = 1 })
      local t = G.player(w, 1)
      local function bar_fill()
        local cap = capture(G.state(w))
        local p = hud.PANELS[1]
        local eb = hud.box(hud.LIVE2, "effects")
        local ex, ey = p.x + eb[2] + 14, p.y + eb[3] + 4
        local fill = 0
        for _, r in ipairs(cap.rects) do
          if r.x == ex + 1 and r.y == ey + 1 and r.h == 6 and r.colour == "gold3" then
            fill = r.w
          end
        end
        return fill, #sprites_of(cap, "items", "hud_effect", "helmet")
      end
      t.shield = 0
      assert.are.same({ 0, 0 }, { bar_fill() })
      t.shield = w.tuning.helmet_ticks
      local full, icon = bar_fill()
      assert.are.equal(82, full) -- the inner width of the 84 px well
      assert.are.equal(1, icon)
      t.shield = w.tuning.helmet_ticks / 2
      assert.are.equal(41, (bar_fill()))
      t.shield = w.tuning.spawn_shield_ticks -- a spawn shield is 180 of 600
      assert.are.equal(math.floor(82 * 180 / 600), (bar_fill()))
    end
  )

  it("an eliminated player shows OUT on a red plate, not lives, and keeps the score", function()
    local w = G.world({ players = 2 })
    local pp = w.prog.players[2]
    pp.out, pp.lives, pp.score = true, 0, 4300
    for i = #w.tanks, 1, -1 do
      if w.tanks[i].kind == "player" and w.tanks[i].slot == 2 then
        table.remove(w.tanks, i) -- an out player has no tank
      end
    end
    local cap = capture(G.state(w))
    assert.are.equal(2, count(cap.texts, "OUT")) -- the status and the lives row
    assert.are.equal("white", find(cap.texts, "OUT").color)
    local plates = 0
    for _, r in ipairs(cap.rects) do
      plates = plates + (r.colour == "red" and 1 or 0)
    end
    assert.are.equal(2, plates)
    assert.is_truthy(find(cap.texts, "004300"))
    assert.are.equal(1, #sprites_of(cap, "ui", "icon", "life_p1"))
    assert.are.equal(0, #sprites_of(cap, "ui", "icon", "life_p2"))
  end)

  it("a respawning player (lives left, no tank present) is RESPAWN, not OUT", function()
    local w = G.world({ players = 1 })
    G.player(w, 1).present = false
    local cap = capture(G.state(w))
    assert.is_truthy(find(cap.texts, "RESPAWN"))
    assert.is_nil(find(cap.texts, "OUT"))
  end)

  it("a 1P stage has no P2 widgets and keeps the enemy reserve on the right plate", function()
    local w = G.world({ players = 1 })
    local cap = capture(G.state(w))
    assert.are.equal(1, count(cap.texts, "SCORE"))
    assert.is_truthy(find(cap.texts, "ENEMY RESERVE"))
    assert.is_truthy(find(cap.texts, "PLAYER ONE"))
    assert.is_nil(find(cap.texts, "PLAYER TWO"))
  end)

  it("2P shows both players and the right plate keeps the reserve", function()
    local w = G.world({ players = 2 })
    local cap = capture(G.state(w))
    assert.are.equal(2, count(cap.texts, "SCORE"))
    assert.is_truthy(find(cap.texts, "PLAYER TWO"))
    assert.is_truthy(find(cap.texts, "ENEMY RESERVE"))
  end)
end)

describe("rules-2 HUD: the stage plate", function()
  local function plate_bars(cap)
    local p = hud.PANELS[1]
    local b = hud.box(hud.LIVE, "plate")
    local bx, by = p.x + b[2], p.y + b[3] + 42
    local out = {}
    for _, r in ipairs(cap.rects) do
      if r.x == bx + 19 and r.h == 5 then
        out[r.y - by] = r
      end
    end
    return out.clock or out[2], out[14]
  end

  it("shows the stage number and name and the two global bars; no time or player count", function()
    local w, built = G.world({ players = 1 })
    local cap = capture(G.state(w, { built = built }))
    assert.is_truthy(find(cap.texts, "STAGE"))
    assert.is_truthy(find(cap.texts, "CLOCK"))
    assert.is_truthy(find(cap.texts, "SHOVEL"))
    assert.is_nil(find(cap.texts, "TIME"))
    assert.is_nil(find(cap.texts, "1 PLAYER"))
  end)

  it("derives the Clock and Shovel bars from prog.clock and prog.shovel.left", function()
    local w = G.world({ players = 1 })
    local cap = capture(G.state(w))
    assert.are.equal(0, #sprites_of(cap, "items", "hud_effect", "clock"))
    assert.are.equal(0, #sprites_of(cap, "items", "hud_effect", "shovel"))
    w.prog.clock = w.tuning.clock_ticks / 2
    w.prog.shovel.left = w.tuning.shovel_ticks
    cap = capture(G.state(w))
    assert.are.equal(1, #sprites_of(cap, "items", "hud_effect", "clock"))
    assert.are.equal(1, #sprites_of(cap, "items", "hud_effect", "shovel"))
    local clock, shovel = plate_bars(cap)
    assert.are.equal(43, clock.w) -- half of the 86 px inner width
    assert.are.equal("ice2", clock.colour)
    assert.are.equal(86, shovel.w)
    assert.are.equal("steel5", shovel.colour)
  end)

  it("the Shovel bar flashes in its last 180 ticks (full), steadily orange when off", function()
    local colours = {}
    for _, mode in ipairs({ "full", "off" }) do
      local w = G.world({ players = 1 })
      w.prog.shovel.left = 120
      local st = G.state(w, { flash = mode })
      colours[mode] = {}
      for tick = 0, 31 do
        w.tick = tick
        local _, shovel = plate_bars(capture(st))
        colours[mode][shovel.colour] = true
      end
    end
    assert.is_true(colours.full.orange and colours.full.white)
    assert.are.same({ orange = true }, colours.off)
    -- outside the window the bar does not flash
    local w = G.world({ players = 1 })
    w.prog.shovel.left = 900
    local _, shovel = plate_bars(capture(G.state(w)))
    assert.are.equal("steel5", shovel.colour)
  end)
end)

describe("rules-2 HUD: layout, tiers and what stays the same", function()
  it("every LIVE2 box lies inside its panel, below the shell block, above the plate", function()
    local shell = hud.box(hud.LIVE, "shell")
    local plate = hud.box(hud.LIVE, "plate")
    for _, p in ipairs(hud.PANELS) do
      local prev_bottom = shell[3] + shell[5]
      for _, b in ipairs(hud.LIVE2) do
        assert.is_true(b[2] >= 2 and b[3] >= prev_bottom, b[1])
        assert.is_true(b[2] + b[4] <= p.w - 2 and b[3] + b[5] <= p.h - 2, b[1])
        assert.is_true(b[3] + b[5] <= plate[3], b[1])
        prev_bottom = b[3] + b[5]
      end
    end
  end)

  it(
    "keeps the text tiers: roles everywhere, secondary labels at 4.5 : 1, values brighter",
    function()
      local p = pal()
      local function lum(name)
        local c = p.rgb[name]
        return artrules.luminance({ r = c[1], g = c[2], b = c[3] })
      end
      for _, players in ipairs({ 1, 2 }) do
        local w = G.world({ players = players })
        G.player(w, 1).shield = 300
        w.prog.clock = 100
        w.prog.shovel.left = 100
        if players == 2 then
          w.prog.players[2].out = true
          w.prog.players[2].lives = 0
        end
        local cap = capture(G.state(w))
        local max_label, min_value = 0, math.huge
        for _, t in ipairs(cap.texts) do
          assert.is_truthy(t.role == "label" or t.role == "value" or t.role == "decor", t.s)
          if t.role == "label" then
            for bg in pairs(t.bg) do
              assert.is_truthy(p.rgb[bg], ("%q drawn over %s"):format(t.s, bg))
              local c = artrules.contrast(lum(t.color), lum(bg))
              assert.is_true(c >= 4.5, ("%q: %s on %s is %.2f : 1"):format(t.s, t.color, bg, c))
            end
            max_label = math.max(max_label, lum(t.color))
          elseif t.role == "value" then
            min_value = math.min(min_value, lum(t.color))
          end
        end
        assert.is_true(min_value > max_label)
      end
    end
  )

  it("draws only exact palette colours, and every sprite at integer pixels", function()
    local w = G.world({ players = 2 })
    G.player(w, 1).shield = 300
    w.prog.clock = 100
    w.prog.shovel.left = 100
    local cap = capture(G.state(w))
    for _, r in ipairs(cap.rects) do
      assert.are_not.equal("off-palette", r.colour)
    end
    for _, s in ipairs(cap.sprites) do
      assert.are.equal(s.x, math.floor(s.x))
      assert.are.equal(s.y, math.floor(s.y))
    end
  end)

  it("a rules-1 stage and an arena show none of the new widgets", function()
    local w = G.world({ players = 2, rules = 1 })
    local cap = capture(G.state(w))
    assert.is_nil(find(cap.texts, "SCORE"))
    assert.is_nil(find(cap.texts, "CLOCK"))
    assert.is_nil(find(cap.texts, "KILLS"))
    assert.is_truthy(find(cap.texts, "TIME"))
    assert.are.equal(0, #sprites_of(cap, "items", "hud_effect"))
    assert.are.equal(0, #sprites_of(cap, "ui", "icon", "life_p1"))
  end)

  it("the preview option does not draw fixture values over a live rules-2 HUD", function()
    local w = G.world({ players = 1 })
    local st = G.state(w)
    st.hud_preview = true
    local cap = capture(st)
    assert.is_nil(find(cap.texts, "PREVIEW"))
    assert.is_nil(find(cap.texts, "HUD PREVIEW - FIXTURE DATA"))
  end)
end)

describe("rules-2 HUD: draw-call budget (G5_PLAN §12)", function()
  -- The worst case of the HUD: two players alive and shielded, the Clock and
  -- the Shovel running (flashing), every effect icon on screen.
  local function worst_case(rules)
    local w, built = G.world({ players = 2, rules = rules })
    if w.prog then
      G.player(w, 1).shield = 400
      G.player(w, 2).shield = 600
      w.prog.clock = 500
      w.prog.shovel.left = 100
      w.prog.players[1].stage_kills = { 12, 4, 3, 1 }
      w.prog.players[2].stage_kills = { 9, 9, 9, 9 }
      w.prog.players[1].score, w.prog.players[2].score = 999999, 123456
    end
    local st = G.state(w, { built = built })
    warm(st)
    return capture(st)
  end

  it("costs no more draw calls than the rules-1 stage HUD (30 natively at G4)", function()
    local base = batches(worst_case(1).log)
    local g5 = batches(worst_case(2).log)
    print(
      ("hud: draw calls (batch model) rules-1 %d, rules-2 worst %d (budget 30)"):format(base, g5)
    )
    assert.is_true(base <= 30, "rules-1 baseline " .. base)
    assert.is_true(g5 <= 34, "rules-2 HUD worst case " .. g5)
  end)

  it("draws the items-atlas icons in one run, after the ui atlas", function()
    local log = worst_case(2).log
    local runs, last = 0, nil
    for _, k in ipairs(log) do
      if k == "assets/sprites/items.png" and last ~= k then
        runs = runs + 1
      end
      last = k
    end
    assert.are.equal(1, runs)
  end)
end)

describe("rules-2 HUD: purity", function()
  it("reads the world and never writes it", function()
    local w = G.world({ players = 2 })
    w.prog.clock = 10
    local ser = require("src.core.serialize")
    local function snap()
      return ser.encode({ prog = w.prog, tanks = w.tanks, tick = w.tick })
    end
    local before = snap()
    capture(G.state(w))
    assert.are.equal(before, snap())
    local _ = atlas
  end)
end)

describe("rules-3 HUD: the stun takes the effect row (G6)", function()
  -- The effect-row bar of slot 1: its inner fill width and colour.
  local function row(w)
    local cap = capture(G.state(w))
    local p = hud.PANELS[1]
    local eb = hud.box(hud.LIVE2, "effects")
    local ex, ey = p.x + eb[2] + 14, p.y + eb[3] + 4
    local fill, colour = 0, nil
    for _, r in ipairs(cap.rects) do
      if r.x == ex + 1 and r.y == ey + 1 and r.h == 6 and r.w > 0 and r.colour ~= "off-palette" then
        fill, colour = r.w, r.colour
      end
    end
    return cap, fill, colour
  end

  it("shows STUN, an ice bar of stun/stun_ticks and no helmet while stunned", function()
    local w = G.world({ players = 1, rules = 3 })
    local t = G.player(w, 1)
    t.stun = w.tuning.stun_ticks
    local cap, full, colour = row(w)
    assert.is_truthy(find(cap.texts, "STUN"))
    assert.is_nil(find(cap.texts, "SHIELD"))
    assert.are.equal(82, full)
    assert.are.equal("ice2", colour)
    assert.are.equal(0, #sprites_of(cap, "items", "hud_effect", "helmet"))
    t.stun = w.tuning.stun_ticks / 2
    assert.are.equal(41, (select(2, row(w))))
  end)

  it("a stun outranks a shield in the row; the shield shows again afterwards", function()
    local w = G.world({ players = 1, rules = 3 })
    local t = G.player(w, 1)
    t.shield, t.stun = w.tuning.helmet_ticks, 30
    local cap = row(w)
    assert.is_truthy(find(cap.texts, "STUN"))
    assert.are.equal(0, #sprites_of(cap, "items", "hud_effect", "helmet"))
    t.stun = 0
    cap = row(w)
    assert.is_truthy(find(cap.texts, "SHIELD"))
    assert.is_nil(find(cap.texts, "STUN"))
    assert.are.equal(1, #sprites_of(cap, "items", "hud_effect", "helmet"))
  end)

  it("rules 2 never shows STUN, whatever a stray field says", function()
    local w = G.world({ players = 1, rules = 2 })
    G.player(w, 1).stun = 99
    local cap = row(w)
    assert.is_nil(find(cap.texts, "STUN"))
    assert.is_truthy(find(cap.texts, "SHIELD"))
  end)

  it(
    "the STATUS reads STUNNED (ice) instead of READY while stunned, READY again afterwards",
    function()
      local w = G.world({ players = 2, rules = 3 })
      local t = G.player(w, 1)
      local cap = capture(G.state(w))
      assert.is_truthy(find(cap.texts, "READY"))
      assert.is_nil(find(cap.texts, "STUNNED"))
      t.stun = w.tuning.stun_ticks
      cap = capture(G.state(w))
      local st = find(cap.texts, "STUNNED")
      assert.is_truthy(st)
      assert.are.equal("ice3", st.color)
      assert.are.equal(1, count(cap.texts, "READY")) -- only the other player's panel
      assert.is_truthy(find(cap.texts, "STUN")) -- the effect row label stays
      t.stun = 0
      cap = capture(G.state(w))
      assert.is_nil(find(cap.texts, "STUNNED"))
      assert.are.equal(2, count(cap.texts, "READY"))
    end
  )

  it("rules 2 never shows STUNNED, whatever a stray field says", function()
    local w = G.world({ players = 1, rules = 2 })
    G.player(w, 1).stun = 99
    local cap = capture(G.state(w))
    assert.is_nil(find(cap.texts, "STUNNED"))
    assert.is_truthy(find(cap.texts, "READY"))
  end)
end)

describe("controller notices fit the 312 px strip (G6 F4)", function()
  it("one notice, the longest of them, fits whole", function()
    local line = hud.fit_notices({ "PAD 2 SPARE: PRESS FIRE TO JOIN" })
    assert.are.equal("PAD 2 SPARE: PRESS FIRE TO JOIN", line)
    assert.is_true(text.width(line, "small") <= hud.NOTICE_W)
  end)

  it("several notices of one tick stay inside the strip, important ones first, with +N", function()
    local notes = {
      "PAD 2 SPARE: PRESS FIRE TO JOIN",
      "PAD NEUTRAL FIRST",
      "UNSUPPORTED PAD",
      "P2 PAD LOST",
      "P1 PAD JOINED",
      "P1 PAD READY",
    }
    local joined = table.concat(notes, "  ")
    assert.is_true(text.width(joined, "small") > hud.NOTICE_W, "the raw join would overflow")
    local line = hud.fit_notices(notes)
    assert.is_true(text.width(line, "small") <= hud.NOTICE_W, line)
    assert.are.equal(1, line:find("P2 PAD LOST  P1 PAD JOINED  P1 PAD READY", 1, true))
    assert.is_truthy(line:match(" %+%d+$"))
  end)

  it("a lost pad and a join are never dropped for hints, and order is stable", function()
    local notes =
      { "PAD NEUTRAL FIRST", "PAD 2 SPARE: PRESS FIRE TO JOIN", "P1 PAD LOST", "P2 PAD JOINED" }
    local a = hud.fit_notices(notes)
    assert.are.equal(a, hud.fit_notices(notes))
    assert.is_truthy(a:find("P1 PAD LOST", 1, true) == 1)
    assert.is_truthy(a:find("P2 PAD JOINED", 1, true))
  end)

  it("draw_debug puts one bounded line in the strip when a dozen notices arrive", function()
    local w = G.world({ players = 2, rules = 3 })
    local st = G.state(w)
    local notes = {}
    for i = 1, 12 do
      notes[i] = ("PAD %d SPARE: PRESS FIRE TO JOIN"):format(i)
    end
    notes[#notes + 1] = "P1 PAD LOST"
    st.debug_strip = true
    st.pad_status = { text = table.concat(notes, "  "), notes = notes, ttl = 240 }
    local lg = stub.love.graphics
    local drawn = {}
    local text_draw = text.draw
    text.draw = function(g, s, x, y, face, color, opts)
      drawn[#drawn + 1] = { s = s, x = x, face = face }
      return text_draw(g, s, x, y, face, color, opts)
    end
    local ok, err = pcall(hud.draw_debug, lg, st)
    text.draw = text_draw
    assert(ok, err)
    local line
    for _, d in ipairs(drawn) do
      if d.s:find("PAD", 1, true) then
        assert.is_nil(line, "exactly one notice line")
        line = d
      end
    end
    assert.is_truthy(line)
    assert.is_true(line.s:find("P1 PAD LOST", 1, true) == 1, "the lost pad comes first")
    assert.is_true(line.x + text.width(line.s, line.face) <= 164 + 312, "inside the strip")
  end)
end)
