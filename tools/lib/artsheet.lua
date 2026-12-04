-- Review sheets and animation previews for the G3 art rounds (G3_PLAN
-- §8.1, §12.3). Pure Lua: composes palette-indexed grids; the LÖVE builder
-- encodes them (integer zoom, nearest). Labels use the original bitmap font
-- (tools/lib/pixfont.lua).

local pixfont = require("tools.lib.pixfont")
local spritec = require("tools.lib.spritec")

local M = {}

local CELL = 28 -- 24 px sprite + 2 px margin on each side

local function text(grid, pal, s, x, y, color, face)
  local c = spritec.idx(pal, color)
  pixfont.draw(function(px, py, col)
    if px >= 0 and py >= 0 and px < grid.w and py < grid.h then
      grid.px[py * grid.w + px + 1] = col
    end
  end, s:upper(), x, y, face or "small", { color = c })
end

local function fill(grid, x, y, w, h, v)
  for yy = y, y + h - 1 do
    for xx = x, x + w - 1 do
      if xx >= 0 and yy >= 0 and xx < grid.w and yy < grid.h then
        grid.px[yy * grid.w + xx + 1] = v
      end
    end
  end
end

-- Representative backgrounds (flat palette colours; the R2 terrain art
-- replaces them on later sheets).
M.BACKGROUNDS = {
  { "asphalt", "asph2" },
  { "brick", "brick2" },
  { "water", "water2" },
  { "forest", "leaf2" },
  { "ice", "ice3" },
}

local function images_by(atlas)
  local by = {}
  for _, im in ipairs(atlas.images) do
    local k = im.name .. "/" .. im.variant
    by[k] = by[k] or { name = im.name, variant = im.variant, list = {} }
    by[k].list[#by[k].list + 1] = im
    if not by[k].order then
      by[k].order = #by + 1
      by[#by + 1] = by[k]
    end
  end
  return by
end

-- Full sheet: every sprite variant, all directions and frames, on a dark
-- (asphalt) row and a bright (ice) row.
local function units_sheet(out, aname)
  local pal = out.palette
  local atlas = out.atlases[aname]
  local groups = images_by(atlas)
  local maxn = 0
  for _, g in ipairs(groups) do
    maxn = math.max(maxn, #g.list)
  end
  local label_w = 64
  local w = label_w + maxn * CELL + 8
  local row_h = 2 * CELL + 4
  local h = 16 + #groups * row_h + 4
  local grid = spritec.new_grid(w, h, spritec.idx(pal, "ink"))
  text(grid, pal, "EAGLE DEFENSE G3 R1  " .. aname .. "  (1 PX = 1 GAME PX)", 4, 4, "steel4")
  local bgs = { spritec.idx(pal, "asph2"), spritec.idx(pal, "ice3") }
  for gi, g in ipairs(groups) do
    local y0 = 16 + (gi - 1) * row_h
    text(grid, pal, g.name, 4, y0 + 8, "steel5")
    text(grid, pal, g.variant, 4, y0 + 16, "metal5")
    for ri, bg in ipairs(bgs) do
      local y = y0 + (ri - 1) * CELL
      fill(grid, label_w, y, #g.list * CELL, CELL, bg)
      for i, im in ipairs(g.list) do
        spritec.blit(grid, im.grid, label_w + (i - 1) * CELL + 2, y + 2)
      end
    end
  end
  return grid
end

-- Line-up: the first variant of every role design facing up, right, down
-- and left, on every background, for silhouette comparison.
local function lineup_sheet(out, aname)
  local pal = out.palette
  local atlas = out.atlases[aname]
  local groups = images_by(atlas)
  local picks = {}
  for _, g in ipairs(groups) do
    if g.list[1].grid.w == 24 then
      picks[#picks + 1] = g
    end
  end
  local per = 4 * CELL
  local w = 8 + #M.BACKGROUNDS * (per + 8)
  local h = 16 + #picks * (CELL + 2) + 4
  local grid = spritec.new_grid(w, h, spritec.idx(pal, "void"))
  text(grid, pal, "LINE-UP: UP RIGHT DOWN LEFT, FRAME 0", 4, 4, "steel4")
  for bi, bg in ipairs(M.BACKGROUNDS) do
    local x0 = 8 + (bi - 1) * (per + 8)
    fill(grid, x0, 14, per, #picks * (CELL + 2) + 2, spritec.idx(pal, bg[2]))
    for pi, g in ipairs(picks) do
      local y = 16 + (pi - 1) * (CELL + 2)
      local col = 0
      for _, im in ipairs(g.list) do
        if im.frame == 0 then
          spritec.blit(grid, im.grid, x0 + col * CELL + 2, y + 2)
          col = col + 1
        end
      end
    end
  end
  return grid
end

-- Close-up: every variant facing up and right (frame 0) on asphalt and ice,
-- for enlarged review (zoomed 8x by the caller).
local function closeup_sheet(out, aname, classes)
  local pal = out.palette
  local atlas = out.atlases[aname]
  local groups = {}
  for _, g in ipairs(images_by(atlas)) do
    if classes[atlas.meta.sprites[g.name].class] then
      groups[#groups + 1] = g
    end
  end
  local w = 4 * CELL + 6
  local h = #groups * (CELL + 1) + 1
  local grid = spritec.new_grid(w, h, spritec.idx(pal, "void"))
  for gi, g in ipairs(groups) do
    local y = (gi - 1) * (CELL + 1) + 1
    fill(grid, 1, y, 2 * CELL, CELL, spritec.idx(pal, "asph2"))
    fill(grid, 2 * CELL + 3, y, 2 * CELL, CELL, spritec.idx(pal, "ice3"))
    local col = 0
    for _, im in ipairs(g.list) do
      if im.frame == 0 and (im.dir == "up" or im.dir == "right") then
        spritec.blit(grid, im.grid, 1 + col * CELL + 2, y + 2)
        spritec.blit(grid, im.grid, 2 * CELL + 3 + col * CELL + 2, y + 2)
        col = col + 1
      end
    end
  end
  return grid
end

-- The R1 hero sheets (units atlas only; the R2 terrain, effects and HUD
-- have their own sheets in tools/lib/r2sheet.lua).
function M.sheets(out)
  local list = {}
  for _, aname in ipairs({ "units" }) do
    list[#list + 1] =
      { name = aname .. "-sheet", grid = units_sheet(out, aname), zooms = { 1, 3, 6 } }
    list[#list + 1] =
      { name = aname .. "-lineup", grid = lineup_sheet(out, aname), zooms = { 1, 4 } }
    list[#list + 1] = {
      name = aname .. "-closeup",
      grid = closeup_sheet(out, aname, { tank = true }),
      zooms = { 8 },
    }
    list[#list + 1] = {
      name = aname .. "-props",
      grid = closeup_sheet(out, aname, { dummy = true, hq = true }),
      zooms = { 8 },
    }
  end
  return list
end

-- Before/after comparison (G3 R1 fix pass): `before` and `after` are two
-- builds (the same palette). One row per sprite variant (in the order of
-- `after`): label, BEFORE (every direction at frame 0, then the up track
-- frames) and AFTER, each on a dark (asphalt) and a bright (ice) band.
-- With `opts.closeup`, only frame 0 facing up and right (for 8x review).
function M.compare(before, after, aname, opts)
  opts = opts or {}
  local pal = after.palette
  assert(before.palette.count == pal.count, "before/after palettes differ")
  for i = 1, pal.count do
    local a, b = pal.colors[i], before.palette.colors[i]
    assert(a.r == b.r and a.g == b.g and a.b == b.b, "before/after palettes differ")
  end
  local function pick(atlas)
    local by = {}
    for _, g in ipairs(images_by(atlas)) do
      local l = {}
      for _, im in ipairs(g.list) do
        local up_track = im.dir == "up" and im.frame > 0
        if opts.closeup then
          if im.frame == 0 and (im.dir == "up" or im.dir == "right") then
            l[#l + 1] = im
          end
        elseif im.frame == 0 or up_track then
          l[#l + 1] = im
        end
      end
      by[g.name .. "/" .. g.variant] = l
    end
    return by
  end
  local b, a = pick(before.atlases[aname]), pick(after.atlases[aname])
  local rows = {}
  for _, g in ipairs(images_by(after.atlases[aname])) do
    local k = g.name .. "/" .. g.variant
    rows[#rows + 1] = { name = g.name, variant = g.variant, before = b[k] or {}, after = a[k] }
  end
  local maxn = 0
  for _, r in ipairs(rows) do
    maxn = math.max(maxn, #r.before, #r.after)
  end
  local label_w = opts.closeup and 0 or 64
  local per = maxn * CELL
  local bands = opts.closeup and 1 or 2
  local row_h = bands * CELL + (opts.closeup and 2 or 4)
  local top = opts.closeup and 1 or 26
  local w = label_w + 2 * per + 12
  local h = top + #rows * row_h + 2
  local grid = spritec.new_grid(w, h, spritec.idx(pal, "void"))
  if not opts.closeup then
    text(grid, pal, "G3 R1 FIX PASS: BEFORE (594B58A), AFTER  (1 PX = 1 GAME PX)", 4, 4, "steel4")
    text(grid, pal, "BEFORE", label_w, 16, "metal5")
    text(grid, pal, "AFTER", label_w + per + 8, 16, "gold4")
  end
  local bgs = { spritec.idx(pal, "asph2"), spritec.idx(pal, "ice3") }
  for ri, r in ipairs(rows) do
    local y0 = top + (ri - 1) * row_h
    if not opts.closeup then
      text(grid, pal, r.name, 4, y0 + 8, "steel5")
      text(grid, pal, r.variant, 4, y0 + 16, "metal5")
    end
    for side, list in ipairs({ r.before, r.after }) do
      local x0 = label_w + (side - 1) * (per + 8) + 2
      for bi = 1, bands do
        local y = y0 + (bi - 1) * CELL
        fill(grid, x0, y, per, CELL, bgs[bi])
        for i, im in ipairs(list) do
          spritec.blit(grid, im.grid, x0 + (i - 1) * CELL + 2, y + 2)
        end
      end
    end
  end
  return grid
end

-- Animation previews: each tank variant drives in a loop over a strip of
-- ground, so the track cycle reads as motion. Frame k of the preview shows
-- track frame k % frames, 1 px of travel per preview frame for the
-- direction shown.
function M.animations(out)
  local anims = {}
  local pal = out.palette
  local bg = spritec.idx(pal, "asph2")
  local mark = spritec.idx(pal, "asph4")
  for _, aname in ipairs({ "units" }) do -- R1 tank previews (R2: tools/lib/r2sheet)
    local atlas = out.atlases[aname]
    for _, g in ipairs(images_by(atlas)) do
      local info = atlas.meta.sprites[g.name]
      if info.frames > 1 then
        local frames = {}
        local n = 12
        for k = 0, n - 1 do
          -- row 0: every palette colour in index order, so a paletted PNG
          -- encoder builds the same palette for every frame (tools/lib/apng)
          local grid = spritec.new_grid(4 * 40, 41, bg)
          for i = 1, pal.count do
            grid.px[i] = i
          end
          for di, dir in ipairs(spritec.DIRS) do
            local x0 = (di - 1) * 40
            -- ground marks every 6 px scroll against the travel direction
            for m = 0, 39 do
              local off = (m + k) % 6
              if off == 0 then
                -- the ground moves opposite to the travel direction
                if dir == "up" then
                  fill(grid, x0 + 2, 40 - m, 2, 1, mark)
                elseif dir == "down" then
                  fill(grid, x0 + 2, 1 + m, 2, 1, mark)
                end
              end
            end
            if dir == "right" or dir == "left" then
              for m = 0, 39 do
                if (m + k) % 6 == 0 then
                  local xx = dir == "right" and x0 + m or x0 + 39 - m
                  fill(grid, xx, 3, 1, 2, mark)
                end
              end
            end
            for _, im in ipairs(g.list) do
              if im.dir == dir and im.frame == k % info.frames then
                spritec.blit(grid, im.grid, x0 + 8, 9)
              end
            end
          end
          frames[#frames + 1] = grid
        end
        anims[#anims + 1] = {
          name = ("%s-%s-%s"):format(aname, g.name, g.variant),
          frames = frames,
          zoom = 4,
          delay_num = 1,
          delay_den = 12,
        }
      end
    end
  end
  return anims
end

-- Horizontal contact strip of an animation's frames (1 px separators).
function M.strip(anim)
  local f1 = anim.frames[1]
  local grid = spritec.new_grid(#anim.frames * (f1.w + 1) - 1, f1.h, 0)
  for i, f in ipairs(anim.frames) do
    spritec.blit(grid, f, (i - 1) * (f1.w + 1), 0)
  end
  return grid
end

return M
