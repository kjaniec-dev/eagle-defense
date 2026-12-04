-- G3 R1 Blender MCP experiment, game side (G3_PLAN §8.2). Pure Lua.
--
-- Turns the quantised Blender renders (art/blender/ab-r1/<subject>.lua, written
-- by art/blender/tank_ab.py: per direction and frame a material grid and a
-- tone grid) into palette-indexed sprites with the SAME material ramps as
-- the hand-authored variant, adds the same 1 px outline, and measures both
-- candidates with the same art rules. It also lays out the blind A/B review
-- sheet. No hand corrections are applied to the Blender candidate: what the
-- owner sees is the deterministic quantisation plus the outline.

local artrules = require("tools.lib.artrules")
local pixfont = require("tools.lib.pixfont")
local spritec = require("tools.lib.spritec")

local M = {}

M.SUBJECTS = {
  { name = "lancer", variant = "p1" },
  { name = "bastion", variant = "s4" },
}

local SLOT = { b = "body", m = "metal", a = "accent", r = "armor" }

-- Grid for one direction/frame of a Blender candidate.
function M.grid(entry, slots, outline)
  local g = spritec.new_grid(24, 24, 0)
  for y = 0, 23 do
    local mrow, trow = entry.mat[y + 1], entry.tone[y + 1]
    for x = 0, 23 do
      local m = mrow:sub(x + 1, x + 1)
      if m ~= "." then
        local ramp = slots[SLOT[m]] or slots.body
        g.px[y * 24 + x + 1] = ramp[tonumber(trow:sub(x + 1, x + 1))]
      end
    end
  end
  -- the hand-authored sprites keep a transparent border for the outline;
  -- clear any Blender pixel on the border so the outline fits the 24 px box
  for i = 0, 23 do
    for _, p in ipairs({ { i, 0 }, { i, 23 }, { 0, i }, { 23, i } }) do
      g.px[p[2] * 24 + p[1] + 1] = 0
    end
  end
  spritec.add_outline(g, outline)
  return g
end

-- Builds { [dir] = { [frame+1] = grid } } for a subject.
function M.candidate(data, variant_slots, outline)
  local out = {}
  for _, dir in ipairs(spritec.DIRS) do
    out[dir] = {}
    for f, entry in ipairs(data.frames[dir]) do
      out[dir][f] = M.grid(entry, variant_slots, outline)
    end
  end
  return out
end

-- Hand-authored images of a sprite variant from a build: { [dir] = { grids } }.
function M.hand(build, name, variant)
  local out = {}
  for _, im in ipairs(build.atlases.units.images) do
    if im.name == name and im.variant == variant then
      out[im.dir] = out[im.dir] or {}
      out[im.dir][im.frame + 1] = im.grid
    end
  end
  return out
end

-- Objective comparison (G3_PLAN §8.2 adoption criteria 1 and 2).
-- Returns { dir_max, dir_total, light_min, light_bad, iou_max, frames_ok }.
function M.measure(set, others, pal, outline_set)
  local r =
    { dir_max = 0, dir_total = 0, light_min = 1, light_bad = 0, iou_max = 0, frames_ok = true }
  local turns = { up = 0, right = 1, down = 2, left = 3 }
  for dir, frames in pairs(set) do
    for f, g in ipairs(frames) do
      local d = artrules.mask_diff(artrules.rotate(set.up[f], turns[dir]), g)
      r.dir_max = math.max(r.dir_max, d)
      r.dir_total = r.dir_total + d
      local c = artrules.light_correlation(g, pal, outline_set)
      r.light_min = math.min(r.light_min, c)
      if c <= 0 then
        r.light_bad = r.light_bad + 1
      end
      if f > 1 and artrules.mask_diff(frames[f - 1], g) ~= 0 then
        r.frames_ok = false
      end
    end
  end
  for _, other in ipairs(others) do
    for dir, frames in pairs(set) do
      r.iou_max = math.max(r.iou_max, artrules.iou(frames[1], other[dir][1]))
    end
  end
  return r
end

-- Deterministic label assignment for the blind sheet: per subject, which of
-- hand-authored (A) and Blender (B) is shown as "X". Seeded by a fixed
-- string so the sheet is reproducible; the key is written separately.
function M.labels(seed)
  local h = 2166136261
  for i = 1, #seed do
    h = (h * 16777619 + seed:byte(i)) % 4294967296
  end
  local out = {}
  for i, s in ipairs(M.SUBJECTS) do
    h = (h * 1103515245 + 12345 + i) % 2147483648
    out[s.name] = (math.floor(h / 65536) % 2 == 0) and { X = "hand", Y = "blender" }
      or { X = "blender", Y = "hand" }
  end
  return out
end

-- Blind A/B sheet: per subject one row; candidate "X" left, "Y" right; each
-- shows up/right/down/left (frame 0) and the up track frames 1-2, on dark
-- asphalt and on bright ice. Only the letters X and Y are printed.
function M.sheet(pal, rows)
  local CELL = 28
  local per = 6 * CELL
  local w = 8 + 2 * (per + 8)
  local h = 14 + #rows * (2 * CELL + 14) + 4
  local g = spritec.new_grid(w, h, spritec.idx(pal, "ink"))
  local function put(px, py, col)
    if px >= 0 and py >= 0 and px < g.w and py < g.h then
      g.px[py * g.w + px + 1] = col
    end
  end
  local function fill(x, y, fw, fh, v)
    for yy = y, y + fh - 1 do
      for xx = x, x + fw - 1 do
        put(xx, yy, v)
      end
    end
  end
  pixfont.draw(put, "G3 R1 BLIND A/B  (LETTERS ARE RANDOMISED PER ROW)", 4, 4, "small", {
    color = spritec.idx(pal, "steel4"),
  })
  local bgs = { spritec.idx(pal, "asph2"), spritec.idx(pal, "ice3") }
  for ri, row in ipairs(rows) do
    local y0 = 14 + (ri - 1) * (2 * CELL + 14)
    for ci, key in ipairs({ "X", "Y" }) do
      local set = row[key]
      local x0 = 8 + (ci - 1) * (per + 8)
      pixfont.draw(put, key, x0, y0, "big", { color = spritec.idx(pal, "white") })
      for bi, bg in ipairs(bgs) do
        local y = y0 + 10 + (bi - 1) * CELL
        fill(x0, y, per, CELL, bg)
        local col = 0
        for _, dir in ipairs(spritec.DIRS) do
          spritec.blit(g, set[dir][1], x0 + col * CELL + 2, y + 2)
          col = col + 1
        end
        for f = 2, #set.up do
          spritec.blit(g, set.up[f], x0 + col * CELL + 2, y + 2)
          col = col + 1
        end
      end
    end
  end
  return g
end

return M
