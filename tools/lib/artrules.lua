-- Measurable art rules (G3_PLAN §11.1, clarification C1). Pure Lua over
-- the palette-indexed images produced by tools/lib/artbuild.lua. These
-- objective checks SUPPORT, but never replace, the owner's art approval.
--
--   palette    every pixel is index 0 (transparent) or a master-palette colour
--              (so alpha is 0 or 255 by construction); palette <= 48 colours
--   sizes      tanks 24 x 24, 4 directions x all frames present
--   outline    gameplay sprites (class tank, dummy, hq): every opaque pixel
--              that borders transparency or the sprite edge is an outline
--              colour (art/src/materials.lua `outline`)
--   frames     track frames keep the silhouette (identical masks) and differ
--              in pixels (the tracks really animate)
--   iou        pairwise silhouette IoU of the tank designs, same direction,
--              frame 0, first variant: <= 0.80 (G3-D11)
--   direction  each direction's mask vs the up mask rotated: <= 4 differing
--              pixels (G3-D11)
--   light      shading follows the top-left light in every direction: the
--              luminance of body pixels correlates positively with -(x + y)
--   hues       terrain atlases only: no colour in a reserved faction hue band
--              with HSV saturation >= 0.45 (ART_DIRECTION §2.2)
--   powerup    (G5 items atlas, classes powerup / shield / hud_icon; see
--              M.check_items) power-up icons: 20 x 20, 1 px dark outline, the
--              plate colour keeps value contrast against the ground ramp, the
--              glyph keeps value contrast against the plate, the red band is
--              allowed (and required) but no other reserved hue is, two pulse
--              frames share one silhouette and differ in pixels, and the six
--              glyph silhouettes are pairwise distinct. shield: 24 x 24, three
--              distinct frames in a cool neutral colour set (no P1 gold, P2
--              teal or power-up red). hud_icon: 9 x 9 with a 1 px outline.

local M = {}

M.MAX_COLORS = 48
M.IOU_MAX = 0.80
M.DIR_MAX_DIFF = 4
M.HUE_SAT_MIN = 0.45
-- Reserved hue bands in degrees (P1 gold, P2 teal, enemy steel, power-up
-- red, armour violet). Checked on terrain only; effects and UI are exempt.
M.RESERVED_HUES = {
  { "p1_gold", 30, 55 },
  { "p2_teal", 150, 180 },
  { "enemy_steel", 210, 235 },
  { "powerup_red", 350, 360 },
  { "powerup_red", 0, 8 },
  { "armor_violet", 255, 285 },
}
M.GAMEPLAY_CLASSES = { tank = true, dummy = true, hq = true, projectile = true }
-- Items atlas classes (G5 WP6a) that also obey the 1 px outline rule.
M.ITEM_OUTLINE_CLASSES = { powerup = true, hud_icon = true }

-- Power-up readability rules (ART_DIRECTION §2.2 and §3: power-ups have the
-- highest value contrast on screen; red is reserved for power-ups).
M.POWERUP = {
  size = 20,
  frames = 2,
  -- ground ramp the plate must stand out from: the dark asphalt ramp and
  -- the lightest ice tone (the dominant tones of the `ground` and `ice`
  -- terrain sprites)
  ground = { "asph1", "asph2", "asph3", "asph4", "ice3" },
  plate_min_contrast = 2.5, -- plate body vs every ground tone
  -- the glyph against the plate body
  glyph_min_contrast = 3.0,
  glyph_min_fraction = 0.5, -- of the glyph pixels
  -- value range of the whole icon (lightest vs darkest body colour)
  range_min_contrast = 8.0,
  red_min_fraction = 0.3, -- of the body pixels in the power-up red band
  glyph_iou_max = 0.8, -- pairwise glyph silhouette overlap
  -- colours that make up the plate itself (the rest of the body is glyph)
  plate_colors = { "red", "crimson", "orange" },
  plate_body = "red",
}
-- Shield overlay: cool neutral colours only.
M.SHIELD = {
  size = 24,
  frames = 3,
  colors = { "steel4", "steel5", "ice2", "ice3", "foam", "white", "water5" },
}
M.HUD_ICON = { size = 9 }

local function srgb_lin(c)
  c = c / 255
  if c <= 0.03928 then
    return c / 12.92
  end
  return ((c + 0.055) / 1.055) ^ 2.4
end

-- WCAG relative luminance of a palette colour.
function M.luminance(col)
  return 0.2126 * srgb_lin(col.r) + 0.7152 * srgb_lin(col.g) + 0.0722 * srgb_lin(col.b)
end

function M.contrast(l1, l2)
  if l1 < l2 then
    l1, l2 = l2, l1
  end
  return (l1 + 0.05) / (l2 + 0.05)
end

function M.hsv(col)
  local r, g, b = col.r / 255, col.g / 255, col.b / 255
  local mx, mn = math.max(r, g, b), math.min(r, g, b)
  local d = mx - mn
  local h = 0
  if d > 0 then
    if mx == r then
      h = 60 * (((g - b) / d) % 6)
    elseif mx == g then
      h = 60 * ((b - r) / d + 2)
    else
      h = 60 * ((r - g) / d + 4)
    end
  end
  local s = mx > 0 and d / mx or 0
  return h, s, mx
end

-- Opaque mask as a set { [y * w + x + 1] = true }.
function M.mask(grid)
  local m, n = {}, 0
  for i = 1, grid.w * grid.h do
    if grid.px[i] ~= 0 then
      m[i] = true
      n = n + 1
    end
  end
  return m, n
end

function M.iou(a, b)
  local inter, union = 0, 0
  for i = 1, a.w * a.h do
    local x, y = a.px[i] ~= 0, b.px[i] ~= 0
    if x and y then
      inter = inter + 1
    end
    if x or y then
      union = union + 1
    end
  end
  return union == 0 and 1 or inter / union
end

-- Rotates a grid clockwise by the quarter turns of `dir`.
function M.rotate(grid, turns)
  local g = grid
  for _ = 1, turns do
    local n = { w = g.h, h = g.w, px = {} }
    for y = 0, g.h - 1 do
      for x = 0, g.w - 1 do
        n.px[x * n.w + (g.h - 1 - y) + 1] = g.px[y * g.w + x + 1]
      end
    end
    g = n
  end
  return g
end

function M.mask_diff(a, b)
  local d = 0
  for i = 1, a.w * a.h do
    if (a.px[i] ~= 0) ~= (b.px[i] ~= 0) then
      d = d + 1
    end
  end
  return d
end

-- Pixels that border transparency or the edge and are not outline colours.
function M.outline_violations(grid, outline_set)
  local bad = {}
  local w, h = grid.w, grid.h
  local function transparent(x, y)
    if x < 0 or y < 0 or x >= w or y >= h then
      return true
    end
    return grid.px[y * w + x + 1] == 0
  end
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local v = grid.px[y * w + x + 1]
      if v ~= 0 and not outline_set[v] then
        if
          transparent(x - 1, y)
          or transparent(x + 1, y)
          or transparent(x, y - 1)
          or transparent(x, y + 1)
        then
          bad[#bad + 1] = { x, y }
        end
      end
    end
  end
  return bad
end

-- Correlation of body-pixel luminance with -(x + y) (top-left light).
function M.light_correlation(grid, pal, outline_set)
  local xs, ls = {}, {}
  for y = 0, grid.h - 1 do
    for x = 0, grid.w - 1 do
      local v = grid.px[y * grid.w + x + 1]
      if v ~= 0 and not outline_set[v] then
        xs[#xs + 1] = -(x + y)
        ls[#ls + 1] = M.luminance(pal.colors[v])
      end
    end
  end
  local n = #xs
  if n < 2 then
    return 0
  end
  local mx, ml = 0, 0
  for i = 1, n do
    mx, ml = mx + xs[i], ml + ls[i]
  end
  mx, ml = mx / n, ml / n
  local sxy, sxx, syy = 0, 0, 0
  for i = 1, n do
    local dx, dl = xs[i] - mx, ls[i] - ml
    sxy, sxx, syy = sxy + dx * dl, sxx + dx * dx, syy + dl * dl
  end
  if sxx == 0 or syy == 0 then
    return 0
  end
  return sxy / math.sqrt(sxx * syy)
end

function M.reserved_hue(col)
  local h, s = M.hsv(col)
  if s < M.HUE_SAT_MIN then
    return nil
  end
  for _, band in ipairs(M.RESERVED_HUES) do
    if h >= band[2] and h <= band[3] then
      return band[1]
    end
  end
  return nil
end

local TURNS = { up = 0, right = 1, down = 2, left = 3 }

-- The owner-approved reserved-hue exceptions (G3_PLAN §18.13, 2026-11-29):
-- exactly these colours, sprites and bands. A declaration in
-- art/src/hue_exceptions.lua is honoured only when its status is approved
-- and every exception equals one of these scopes exactly.
M.APPROVED_HUE_EXCEPTIONS = {
  {
    colors = { "brick1", "brick2" },
    sprites = { "brick", "brick_edge", "brick_chip", "rubble" },
    band = "powerup_red",
  },
  {
    colors = { "water1", "water2", "water3" },
    sprites = { "water", "shore" },
    band = "enemy_steel",
  },
}

M.HUE_ATLASES =
  { "terrain", "terrain_countryside", "terrain_industrial", "terrain_winter", "terrain_stronghold" }

local function same_list(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

-- Problems of a hue-exception declaration (empty when it is approved and
-- every exception matches an owner-approved scope exactly).
function M.hue_exception_problems(decl)
  local problems = {}
  if not decl then
    return problems
  end
  if type(decl.status) ~= "string" or not decl.status:match("^APPROVED") then
    problems[#problems + 1] = ("hue exceptions not approved (status %q)"):format(
      tostring(decl.status)
    )
  end
  if not same_list(decl.atlases or {}, M.HUE_ATLASES) then
    problems[#problems + 1] = "hue exception atlases differ from the approved scope"
  end
  for _, ex in ipairs(decl.exceptions or {}) do
    local ok = false
    for _, ap in ipairs(M.APPROVED_HUE_EXCEPTIONS) do
      if
        ex.band == ap.band
        and same_list(ex.colors or {}, ap.colors)
        and same_list(ex.sprites or {}, ap.sprites)
      then
        ok = true
      end
    end
    if not ok then
      local msg = "hue exception %s in %s (%s) is not an owner-approved scope"
      problems[#problems + 1] = msg:format(
        table.concat(ex.colors or {}, "/"),
        table.concat(ex.sprites or {}, "/"),
        tostring(ex.band)
      )
    end
  end
  return problems
end

-- The declared exception (art/src/hue_exceptions.lua) covering colour
-- `cname` of the reserved band `band` in sprite `sprite`, or nil. Nothing
-- is covered unless the whole declaration is approved (above).
function M.hue_exception(decl, sprite, cname, band, atlas)
  if #M.hue_exception_problems(decl) > 0 then
    return nil
  end
  local allowed = false
  for _, name in ipairs(decl and decl.atlases or {}) do
    allowed = allowed or name == (atlas or "terrain")
  end
  if not allowed then
    return nil
  end
  for _, ex in ipairs(decl and decl.exceptions or {}) do
    if ex.band == band then
      local c_ok, s_ok = false, false
      for _, n in ipairs(ex.colors) do
        c_ok = c_ok or n == cname
      end
      for _, n in ipairs(ex.sprites) do
        s_ok = s_ok or n == sprite
      end
      if c_ok and s_ok then
        return ex
      end
    end
  end
  return nil
end

-- Items atlas rules (G5 WP6a, classes powerup / shield / hud_icon). Appends
-- problems through `fail` and report lines to `lines`. A no-op for atlases
-- without these classes.
function M.check_items(out, aname, atlas, fail, lines)
  local pal, mats = out.palette, out.materials
  local by = {}
  for _, im in ipairs(atlas.images) do
    by[im.name .. "/" .. im.variant .. "/" .. im.frame] = im.grid
  end
  local names = {}
  for name in pairs(atlas.meta.sprites) do
    names[#names + 1] = name
  end
  table.sort(names)
  local function lum_of(name)
    return M.luminance(pal.colors[pal.index[name]])
  end
  local function set_of(list)
    local t = {}
    for _, n in ipairs(list) do
      t[pal.index[n]] = true
    end
    return t
  end
  local function same_pixels(a, b)
    for i = 1, a.w * a.h do
      if a.px[i] ~= b.px[i] then
        return false
      end
    end
    return true
  end
  -- body pixels: opaque and not an outline colour
  local function body_pixels(grid)
    local list = {}
    for i = 1, grid.w * grid.h do
      local v = grid.px[i]
      if v ~= 0 and not mats.outline[v] then
        list[#list + 1] = v
      end
    end
    return list
  end
  for _, name in ipairs(names) do
    local info = atlas.meta.sprites[name]
    if info.class == "powerup" then
      local R = M.POWERUP
      if info.w ~= R.size or info.h ~= R.size then
        fail("%s: power-up size %dx%d (must be %dx%d)", name, info.w, info.h, R.size, R.size)
      end
      if info.frames ~= R.frames then
        fail("%s: %d pulse frames (must be %d)", name, info.frames, R.frames)
      end
      local plate_lum = lum_of(R.plate_body)
      for _, g in ipairs(R.ground) do
        local c = M.contrast(plate_lum, lum_of(g))
        if c < R.plate_min_contrast then
          fail(
            "%s: plate %s vs ground %s contrast %.2f < %.2f",
            name,
            R.plate_body,
            g,
            c,
            R.plate_min_contrast
          )
        end
      end
      local plate_set = set_of(R.plate_colors)
      local glyphs, worst_frac, worst_range = {}, 1, math.huge
      for _, v in ipairs(info.variants) do
        local f1, f2 = by[name .. "/" .. v .. "/0"], by[name .. "/" .. v .. "/1"]
        if not (f1 and f2) then
          fail("%s/%s: missing a pulse frame", name, v)
        else
          if M.mask_diff(f1, f2) ~= 0 then
            fail("%s/%s: the pulse frames have different silhouettes", name, v)
          end
          if same_pixels(f1, f2) then
            fail("%s/%s: pulse frame 2 equals frame 1 (the plate highlight must differ)", name, v)
          end
          for f, g in ipairs({ f1, f2 }) do
            local body = body_pixels(g)
            local red, lo, hi, seen = 0, math.huge, 0, {}
            for _, px in ipairs(body) do
              local col = pal.colors[px]
              local band = M.reserved_hue(col)
              if band == "powerup_red" then
                red = red + 1
              elseif band and not seen[col.name] then
                seen[col.name] = true
                fail("%s/%s/%d: uses reserved hue %s (%s)", name, v, f - 1, band, col.name)
              end
              local l = M.luminance(col)
              lo, hi = math.min(lo, l), math.max(hi, l)
            end
            if #body == 0 or red / #body < R.red_min_fraction then
              fail(
                "%s/%s/%d: only %d of %d body pixels in the power-up red band (min %.2f)",
                name,
                v,
                f - 1,
                red,
                #body,
                R.red_min_fraction
              )
            end
            local range = #body > 0 and M.contrast(hi, lo) or 0
            worst_range = math.min(worst_range, range)
            if range < R.range_min_contrast then
              fail("%s/%s/%d: value range %.2f < %.2f", name, v, f - 1, range, R.range_min_contrast)
            end
          end
          -- glyph = body pixels that are not plate colours (first frame)
          local mask, n, good = {}, 0, 0
          for i = 1, f1.w * f1.h do
            local px = f1.px[i]
            if px ~= 0 and not mats.outline[px] and not plate_set[px] then
              mask[i] = true
              n = n + 1
              if M.contrast(M.luminance(pal.colors[px]), plate_lum) >= R.glyph_min_contrast then
                good = good + 1
              end
            end
          end
          if n == 0 then
            fail("%s/%s: no glyph pixels", name, v)
          else
            worst_frac = math.min(worst_frac, good / n)
            if good / n < R.glyph_min_fraction then
              fail(
                "%s/%s: only %.0f%% of the glyph has contrast >= %.1f vs the plate (min %.0f%%)",
                name,
                v,
                100 * good / n,
                R.glyph_min_contrast,
                100 * R.glyph_min_fraction
              )
            end
          end
          glyphs[#glyphs + 1] = { variant = v, mask = mask, size = f1.w * f1.h }
        end
      end
      local worst_iou = 0
      for i = 1, #glyphs do
        for j = i + 1, #glyphs do
          local inter, union = 0, 0
          for k = 1, glyphs[i].size do
            local a, b = glyphs[i].mask[k], glyphs[j].mask[k]
            if a and b then
              inter = inter + 1
            end
            if a or b then
              union = union + 1
            end
          end
          local v = union == 0 and 1 or inter / union
          worst_iou = math.max(worst_iou, v)
          if v > R.glyph_iou_max then
            fail(
              "%s: glyph silhouettes %s vs %s overlap %.3f > %.2f",
              name,
              glyphs[i].variant,
              glyphs[j].variant,
              v,
              R.glyph_iou_max
            )
          end
        end
      end
      lines[#lines + 1] = (
        "%s %s: %d icons, glyph IoU worst %.3f (max %.2f), glyph/plate contrast share min %.2f,"
        .. " value range min %.1f"
      ):format(aname, name, #glyphs, worst_iou, R.glyph_iou_max, worst_frac, worst_range)
    elseif info.class == "shield" then
      local R = M.SHIELD
      if info.w ~= R.size or info.h ~= R.size then
        fail("%s: shield size %dx%d (must be %dx%d)", name, info.w, info.h, R.size, R.size)
      end
      if info.frames ~= R.frames then
        fail("%s: %d frames (must be %d)", name, info.frames, R.frames)
      end
      local allowed = set_of(R.colors)
      for _, v in ipairs(info.variants) do
        local seen = {}
        for f = 0, info.frames - 1 do
          local g = by[name .. "/" .. v .. "/" .. f]
          if g then
            for i = 1, g.w * g.h do
              local px = g.px[i]
              if px ~= 0 and not allowed[px] and not seen[px] then
                seen[px] = true
                fail(
                  "%s/%s/%d: colour %s is not in the cool shield set",
                  name,
                  v,
                  f,
                  pal.colors[px].name
                )
              end
              if px ~= 0 and M.reserved_hue(pal.colors[px]) and not seen[-px] then
                seen[-px] = true
                fail(
                  "%s/%s/%d: shield uses reserved hue %s (%s)",
                  name,
                  v,
                  f,
                  M.reserved_hue(pal.colors[px]),
                  pal.colors[px].name
                )
              end
            end
            local prev = f > 0 and by[name .. "/" .. v .. "/" .. (f - 1)]
            if prev and same_pixels(prev, g) then
              fail("%s/%s: frame %d equals frame %d", name, v, f, f - 1)
            end
          end
        end
      end
    elseif info.class == "hud_icon" then
      if info.w ~= M.HUD_ICON.size or info.h ~= M.HUD_ICON.size then
        fail("%s: HUD icon size %dx%d (must be %d)", name, info.w, info.h, M.HUD_ICON.size)
      end
    end
  end
end

-- Runs every rule over a build result. Returns { problems = {...}, lines = {...} }.
function M.check(out)
  local problems, lines = {}, {}
  local pal, mats = out.palette, out.materials
  local function fail(fmt, ...)
    problems[#problems + 1] = fmt:format(...)
  end
  if pal.count > M.MAX_COLORS then
    fail("palette has %d colours (max %d)", pal.count, M.MAX_COLORS)
  end
  lines[#lines + 1] = ("palette: %d colours (max %d)"):format(pal.count, M.MAX_COLORS)
  local tanks = {}
  for _, aname in ipairs(out.order) do
    local atlas = out.atlases[aname]
    local idx = {}
    for _, im in ipairs(atlas.images) do
      local info = atlas.meta.sprites[im.name]
      for i = 1, im.grid.w * im.grid.h do
        local v = im.grid.px[i]
        if v ~= 0 and not pal.colors[v] then
          fail(
            "%s %s/%s/%s/%d: pixel index %d not in the palette",
            aname,
            im.name,
            im.variant,
            im.dir,
            im.frame,
            v
          )
          break
        end
      end
      if M.GAMEPLAY_CLASSES[info.class] or M.ITEM_OUTLINE_CLASSES[info.class] then
        local bad = M.outline_violations(im.grid, mats.outline)
        if #bad > 0 then
          fail(
            "%s/%s/%s/%d: %d edge pixel(s) not in the outline set, first at (%d,%d)",
            im.name,
            im.variant,
            im.dir,
            im.frame,
            #bad,
            bad[1][1],
            bad[1][2]
          )
        end
      end
      if info.terrain then
        local reported = {}
        for i = 1, im.grid.w * im.grid.h do
          local v = im.grid.px[i]
          local band = v ~= 0 and M.reserved_hue(pal.colors[v])
          if band then
            local cname = pal.colors[v].name
            local ex = M.hue_exception(out.hue_exceptions, im.name, cname, band, aname)
            if ex then
              ex.used = ex.used or {}
              ex.used[aname .. "/" .. im.name .. ":" .. cname] = true
            elseif not reported[cname] then
              reported[cname] = true
              fail("%s/%s: terrain uses reserved hue %s (%s)", im.name, im.variant, band, cname)
            end
          end
        end
      end
      idx[im.name .. "/" .. im.variant .. "/" .. im.dir .. "/" .. im.frame] = im
    end
    M.check_items(out, aname, atlas, fail, lines)
    -- sizes, frames, directions, light
    for name, info in pairs(atlas.meta.sprites) do
      if info.class == "tank" then
        if info.w ~= 24 or info.h ~= 24 then
          fail("%s: tank size %dx%d (must be 24x24)", name, info.w, info.h)
        end
        if info.frames < 2 or info.frames > 3 then
          fail("%s: %d track frames (must be 2-3)", name, info.frames)
        end
        tanks[#tanks + 1] = { name = name, info = info, idx = idx }
      end
      if info.dirs then
        for _, vname in ipairs(info.variants) do
          for f = 0, info.frames - 1 do
            local up = idx[name .. "/" .. vname .. "/up/" .. f]
            for dir, t in pairs(TURNS) do
              local im = idx[name .. "/" .. vname .. "/" .. dir .. "/" .. f]
              if not im then
                fail("%s/%s: missing %s frame %d", name, vname, dir, f)
              else
                local d = M.mask_diff(M.rotate(up.grid, t), im.grid)
                if d > M.DIR_MAX_DIFF then
                  fail(
                    "%s/%s/%s/%d: %d px differ from the rotated up mask (max %d)",
                    name,
                    vname,
                    dir,
                    f,
                    d,
                    M.DIR_MAX_DIFF
                  )
                end
                if info.class == "tank" or info.class == "dummy" then
                  local c = M.light_correlation(im.grid, pal, mats.outline)
                  if c <= 0 then
                    fail(
                      "%s/%s/%s/%d: shading does not follow the top-left light (r = %.3f)",
                      name,
                      vname,
                      dir,
                      f,
                      c
                    )
                  end
                end
                if f > 0 then
                  local prev = idx[name .. "/" .. vname .. "/" .. dir .. "/" .. (f - 1)]
                  if M.mask_diff(prev.grid, im.grid) ~= 0 then
                    fail("%s/%s/%s: track frame %d changes the silhouette", name, vname, dir, f)
                  end
                  local same = true
                  for i = 1, im.grid.w * im.grid.h do
                    if im.grid.px[i] ~= prev.grid.px[i] then
                      same = false
                      break
                    end
                  end
                  if same then
                    fail("%s/%s/%s: track frame %d equals frame %d", name, vname, dir, f, f - 1)
                  end
                end
              end
            end
          end
        end
      end
    end
  end
  -- declared hue exceptions: reported on every run; a stale, unapproved or
  -- widened one is an error
  for _, msg in ipairs(M.hue_exception_problems(out.hue_exceptions)) do
    fail("%s", msg)
  end
  if out.hue_exceptions then
    for _, ex in ipairs(out.hue_exceptions.exceptions) do
      local keys = {}
      for k in pairs(ex.used or {}) do
        keys[#keys + 1] = k
      end
      table.sort(keys)
      if #keys == 0 then
        fail(
          "hue exception %s (%s) matches no pixel: remove it",
          table.concat(ex.colors, "/"),
          ex.band
        )
      else
        lines[#lines + 1] = ("hue EXCEPTION %s: %s in %s (%s) -- %s"):format(
          out.hue_exceptions.status,
          table.concat(ex.colors, "/"),
          ex.band,
          table.concat(keys, ", "),
          ex.reason
        )
      end
      ex.used = nil
    end
  end
  -- pairwise silhouette IoU of the tank designs (first variant, frame 0)
  table.sort(tanks, function(a, b)
    return a.name < b.name
  end)
  local worst = 0
  for i = 1, #tanks do
    for j = i + 1, #tanks do
      local a, b = tanks[i], tanks[j]
      local va, vb = a.info.variants[1], b.info.variants[1]
      local row = {}
      for _, dir in ipairs({ "up", "right", "down", "left" }) do
        local ia = a.idx[a.name .. "/" .. va .. "/" .. dir .. "/0"]
        local ib = b.idx[b.name .. "/" .. vb .. "/" .. dir .. "/0"]
        if ia and ib then
          local v = M.iou(ia.grid, ib.grid)
          worst = math.max(worst, v)
          row[#row + 1] = ("%s %.3f"):format(dir, v)
          if v > M.IOU_MAX then
            fail("silhouette IoU %s vs %s (%s) = %.3f > %.2f", a.name, b.name, dir, v, M.IOU_MAX)
          end
        end
      end
      lines[#lines + 1] = ("iou %s/%s: %s"):format(a.name, b.name, table.concat(row, ", "))
    end
  end
  lines[#lines + 1] = ("iou worst pair: %.3f (max %.2f)"):format(worst, M.IOU_MAX)
  return { problems = problems, lines = lines }
end

return M
