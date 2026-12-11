-- G5 art review sheet (WP6b): a deterministic, CPU-only composition of the
-- G5 presentation art from the built atlases and the runtime's own pure
-- modules (src/render/skin_flash for the carrier and Clock tints). Pure
-- Lua: the caller (tools/art_review_sheet) supplies pixel readers and
-- encodes the PNG, so the layout and the pixels are testable without LÖVE.
--
-- Contents (every sprite at 1 texel per pixel, integer positions):
--   POWER-UPS   the six pick-up icons, both pulse frames
--   SHIELD      the three ring frames over a tank, and the HUD effect icons
--   TINTS       enemy sprites: base, carrier red, carrier white, carrier
--               crimson (reduced flash), Clock ice
-- It is a review aid only. The game never loads it.

local skin_flash = require("src.render.skin_flash")
local pixfont = require("tools.lib.pixfont")

local M = {}

M.WIDTH = 272
M.BG = "ink"
M.LABEL = "white"
M.PANEL = "steel1"
M.DIM = "steel5"

local function new_canvas(w, h, bg)
  local px = {}
  for i = 1, w * h do
    px[i] = bg
  end
  return { w = w, h = h, px = px }
end

local function put(c, x, y, name)
  if x >= 0 and y >= 0 and x < c.w and y < c.h then
    c.px[y * c.w + x + 1] = name
  end
end

local function fill(c, x, y, w, h, name)
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do
      put(c, xx, yy, name)
    end
  end
end

local function label(c, s, x, y)
  pixfont.draw(function(px, py, col)
    put(c, px, py, col)
  end, s:upper(), x, y, "small", { color = M.LABEL })
end

-- The palette names of one atlas rectangle: false where transparent.
local function classify(reader, pal, rect, w, h)
  local function get(x, y)
    return reader.get(rect[1] + x, rect[2] + y)
  end
  return skin_flash.classify(get, w, h, pal)
end

local function blit(c, names, w, h, x, y)
  for yy = 0, h - 1 do
    for xx = 0, w - 1 do
      local n = names[yy * w + xx + 1]
      if n then
        put(c, x + xx, y + yy, n)
      end
    end
  end
end

local function sprite(meta, name, variant, dir, frame)
  local s = assert(meta.sprites[name], "g5sheet: no sprite " .. name)
  local r = s.rects[variant][s.dirs and dir or "up"][frame]
  return s, r
end

-- Sorted keys of a table (a deterministic order; never pairs() order).
local function sorted(t)
  local out = {}
  for k in pairs(t) do
    out[#out + 1] = k
  end
  table.sort(out)
  return out
end

M.TINT_SPRITES = {
  { "sentinel", "enemy" },
  { "wasp", "enemy" },
  { "hammer", "enemy" },
  { "bastion", "s4" },
}

-- ctx = { pal, units = reader, items = reader } where a reader is
-- { meta = decoded atlas metadata, get = function(x, y) -> r, g, b, a (0..255) }.
-- Returns the canvas { w, h, px = { palette name ... } }.
function M.compose(ctx)
  local pal = ctx.pal
  local items, units = ctx.items, ctx.units
  local rows = #M.TINT_SPRITES
  local H = 8 + 28 + 8 + 32 + 8 + rows * 28 + 4
  local c = new_canvas(M.WIDTH, H, M.BG)
  local y = 1

  -- power-ups
  label(c, "POWER-UPS (2 PULSE FRAMES)", 2, y)
  y = y + 8
  local x = 2
  for _, kind in ipairs(sorted(items.meta.sprites.powerup.rects)) do
    for frame = 1, 2 do
      local s, r = sprite(items.meta, "powerup", kind, "up", frame)
      local names = classify(items, pal, r, s.w, s.h)
      fill(c, x, y, 22, 22, M.PANEL)
      blit(c, names, s.w, s.h, x + 1, y + 1)
      x = x + 22
    end
  end
  y = y + 28

  -- shield rings over a tank, and the HUD effect icons
  label(c, "SHIELD RING (3 FRAMES) / HUD EFFECT ICONS", 2, y)
  y = y + 8
  x = 2
  local tank_s, tank_r = sprite(units.meta, "sentinel", "enemy", "up", 1)
  local tank = classify(units, pal, tank_r, tank_s.w, tank_s.h)
  for frame = 1, 3 do
    local s, r = sprite(items.meta, "shield", "ring", "up", frame)
    fill(c, x, y, 28, 28, M.PANEL)
    blit(c, tank, tank_s.w, tank_s.h, x + 2, y + 2)
    blit(c, classify(items, pal, r, s.w, s.h), s.w, s.h, x + 2, y + 2)
    x = x + 30
  end
  x = x + 8
  for _, kind in ipairs(sorted(items.meta.sprites.hud_effect.rects)) do
    local s, r = sprite(items.meta, "hud_effect", kind, "up", 1)
    fill(c, x, y, 13, 13, M.PANEL)
    blit(c, classify(items, pal, r, s.w, s.h), s.w, s.h, x + 2, y + 2)
    x = x + 15
  end
  y = y + 32

  -- tints
  label(c, "TINTS: BASE / RED / WHITE / CRIMSON / ICE", 2, y)
  y = y + 8
  for _, e in ipairs(M.TINT_SPRITES) do
    local s, r = sprite(units.meta, e[1], e[2], "up", 1)
    local names, bands = classify(units, pal, r, s.w, s.h)
    x = 2
    fill(c, x, y, 26, 26, M.PANEL)
    blit(c, names, s.w, s.h, x + 1, y + 1)
    for _, ramp_name in ipairs({ "red", "white", "crimson", "ice" }) do
      x = x + 28
      fill(c, x, y, 26, 26, M.PANEL)
      blit(
        c,
        skin_flash.apply(names, bands, skin_flash.TINT_RAMPS[ramp_name]),
        s.w,
        s.h,
        x + 1,
        y + 1
      )
    end
    label(c, e[1] .. " " .. e[2], x + 32, y + 10)
    y = y + 28
  end
  return c
end

-- Raster bytes: RGBA8 of the canvas at an integer zoom (nearest neighbour).
function M.rgba(c, pal, zoom)
  assert(zoom >= 1 and zoom == math.floor(zoom), "g5sheet: integer zoom")
  local rows = {}
  for y = 0, c.h - 1 do
    local row = {}
    for x = 0, c.w - 1 do
      local col = assert(pal.rgb[c.px[y * c.w + x + 1]], "g5sheet: off-palette pixel")
      row[x + 1] = string.char(col[1], col[2], col[3], 255):rep(zoom)
    end
    local line = table.concat(row)
    for _ = 1, zoom do
      rows[#rows + 1] = line
    end
  end
  return c.w * zoom, c.h * zoom, table.concat(rows)
end

-- ------------------------------------------------------------------
-- The consolidated review package (G5_PLAN §8.7): the pure part of the
-- panel tool (tools/art_review_sheet). The real-presentation panels are
-- drawn with LÖVE canvases; what is decided here without LÖVE is the file
-- list, the grid maths, the nearest-neighbour upscale and the README.

-- Every file of the package: id, file (1x; the 3x raster adds "-3x"), the
-- panel's title and what the owner is asked to judge.
M.PANELS = {
  {
    id = "sheet",
    file = "review_sheet.png",
    title = "Atlas sheet (pure composition, no renderer)",
    judge = "Icon plate and glyph silhouettes, palette, the shield ring frames, the HUD effect "
      .. "icons, and the derived carrier, Clock and crimson tints of the four enemy archetypes "
      .. "straight from the atlases.",
  },
  {
    id = "items",
    file = "review_items.png",
    title = "Power-up icons on every ground",
    judge = "All six icons, both pulse frames, on plain ground, forest (the icon is drawn above "
      .. "the canopy), ice and between steel walls: silhouette, contrast against each ground, "
      .. "that the red plate reads as an item and not as terrain.",
  },
  {
    id = "cues",
    file = "review_cues.png",
    title = "Carrier cue, shield ring and Clock tint",
    judge = "Carrier cue in the full, reduced and off flash modes (red/white, red/crimson, steady "
      .. "red) and with the cue concealed under forest; the shield ring on a P1 gold and a P2 "
      .. "teal tank (a spawn shield and a Helmet are the same ring) and concealed under forest; "
      .. "the Clock tint on the four enemy archetypes, in every flash mode, on a carrier and "
      .. "under forest. Lit columns show the lighting and bloom passes emit nothing for a "
      .. "concealed tank.",
  },
  {
    id = "shovel",
    file = "review_shovel.png",
    title = "Shovel: enclosure, warning blink, gaps, restore",
    judge = "The HQ enclosure as brick, as steel, the warning blink in both looks (full and "
      .. "reduced) and with the blink off, a shot-open gap and a pending block that the warning "
      .. "never paints over (F4), and the restored fresh brick. Does steel read as steel next "
      .. "to the brick look.",
  },
  {
    id = "hud",
    file = "review_hud.png",
    title = "HUD states, 1P and 2P, rules 2",
    judge = "Score, next extra life, lives, OUT, the shield bar, the Clock and Shovel bars "
      .. "(also the Shovel bar in its warning window in each flash mode) and the four stage "
      .. "kill counts, with the battlefield cut out (side panels only).",
  },
  {
    id = "overlays",
    file = "review_overlays.png",
    title = "Overlays: tally, game over, campaign complete",
    judge = "The stage tally (2P with Grenade kills, 1P), game over for both reasons and the "
      .. "provisional campaign-complete screen, drawn by src/ui/overlays.lua from sample data "
      .. "over the battlefield.",
  },
  {
    id = "worst",
    file = "review_worst_case.png",
    title = "Worst-case frame (as played, lit)",
    judge = "Two shields, a power-up, Shovel steel in its warning window, the Clock tint on the "
      .. "frozen enemies, three carriers and the full 2P HUD in one frame, with the lighting "
      .. "and bloom passes on (the default). The same frame as the render-check scenario "
      .. "worst_case, which also verified it.",
  },
  {
    id = "worst_unlit",
    file = "review_worst_case_unlit.png",
    title = "Worst-case frame, post effects off",
    judge = "The same frame with lighting and bloom off: the palette-pure world canvas, to "
      .. "judge silhouettes and colours without the post passes.",
  },
}

-- The file name of a panel at integer zoom k: review_items.png at 1x,
-- review_items-3x.png at 3x.
function M.zoom_name(file, k)
  if k == 1 then
    return file
  end
  return (file:gsub("%.png$", "")) .. "-" .. k .. "x.png"
end

-- Positions of `count` cells of cw x ch on a grid of `cols` columns with
-- `gap` between them, from (x0, y0): { cells = { { x, y } ... }, w, h } where
-- w and h are the extents from (0, 0) to the far edge of the last cell.
function M.grid(count, cols, cw, ch, gap, x0, y0)
  assert(count >= 0 and cols >= 1 and cw >= 1 and ch >= 1 and gap >= 0, "g5sheet: grid")
  local cells = {}
  local right, bottom = x0, y0
  for i = 0, count - 1 do
    local x = x0 + (i % cols) * (cw + gap)
    local y = y0 + math.floor(i / cols) * (ch + gap)
    cells[#cells + 1] = { x, y }
    right = math.max(right, x + cw)
    bottom = math.max(bottom, y + ch)
  end
  return { cells = cells, w = right, h = bottom }
end

-- RGBA8 bytes `bytes` of w x h scaled by the integer k (nearest neighbour):
-- returns bytes, w * k, h * k.
function M.upscale(bytes, w, h, k)
  assert(k >= 1 and k == math.floor(k), "g5sheet: integer zoom")
  assert(#bytes == w * h * 4, "g5sheet: size mismatch")
  local out = {}
  for y = 0, h - 1 do
    local row = {}
    local base = y * w * 4
    for x = 0, w - 1 do
      local o = base + x * 4 + 1
      row[x + 1] = bytes:sub(o, o + 3):rep(k)
    end
    local line = table.concat(row)
    for _ = 1, k do
      out[#out + 1] = line
    end
  end
  return table.concat(out), w * k, h * k
end

-- Width in pixels of a small-face label.
function M.text_width(s)
  return pixfont.width(s, "small")
end

-- The README of the package. `entries` = { { panel = <M.PANELS entry>,
-- sizes = { [1] = "WxH", [3] = "WxH" }, sha = { [1] = hex, [3] = hex } } },
-- `checks` = lines the tool verified. Plain deterministic text.
function M.readme(entries, checks)
  local out = {
    "# G5 art review package (sandbox evidence)",
    "",
    "One consolidated review of every new G5 visual (G5_PLAN section 8.7). Generated by",
    "`tools/review_art_sheet.sh` (which runs `love tools/art_review_sheet` twice and compares",
    "the bytes); do not edit by hand.",
    "",
    "**Sandbox evidence only.** Rendered on Linux under Xvfb with software GL (llvmpipe),",
    "through the real presentation code (`src/render/arena_view.lua`, `src/ui/hud.lua`,",
    "`src/ui/overlays.lua`) into a real 640 x 360 canvas. It shows composition, silhouette,",
    "palette and contrast. It is NOT native rendering and says nothing about native colour,",
    "lighting, bloom or CRT on a real display: the owner's art verdict is given in the single",
    "native gameplay session (G5_PLAN section 8.7).",
    "",
    "Every panel exists at 1x (1 canvas texel = 1 PNG pixel) and 3x (exact nearest-neighbour",
    "upscale, no smoothing). Scenes are frozen frames of real campaign stages (rules 2): the",
    "world is arranged between ticks (terrain, positions, shield and carrier flags, Clock and",
    "Shovel counters, power-up), the simulation is never stepped and the presentation only",
    "reads it. The PNG bytes are deterministic (two runs, identical SHA-256).",
    "",
    "Reading the 3x panels: 1 texel is 3 pixels; view them at 100 percent.",
    "",
  }
  for _, e in ipairs(entries) do
    out[#out + 1] = "## " .. e.panel.title
    out[#out + 1] = ""
    out[#out + 1] = "- Files: `"
      .. e.panel.file
      .. "` ("
      .. e.sizes[1]
      .. "), `"
      .. M.zoom_name(e.panel.file, 3)
      .. "` ("
      .. e.sizes[3]
      .. ")"
    out[#out + 1] = "- SHA-256 1x: `" .. e.sha[1] .. "`"
    out[#out + 1] = "- SHA-256 3x: `" .. e.sha[3] .. "`"
    out[#out + 1] = "- Judge: " .. e.panel.judge
    out[#out + 1] = ""
  end
  out[#out + 1] = "## Checks the tool made while rendering"
  out[#out + 1] = ""
  for _, c in ipairs(checks) do
    out[#out + 1] = "- " .. c
  end
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

return M
