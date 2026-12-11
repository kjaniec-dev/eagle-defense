-- G5 world painters (G5_PLAN §8.4, F4): the uncollected power-up, shield
-- rings and the field-wide grenade flash. Called by src/render/arena_view.lua
-- with its draw context `d` ({ lg, w, p (presentation), view, fx0, fy0,
-- settings, silhouette }); they read the world and the presentation state
-- and never write either. Every sprite is drawn at integer pixels, with no
-- rotation or scale, at colour (1, 1, 1, 1).
--
--   * Power-up: prog.powerup { id, kind, x, y } (x, y the 256 u box's
--     top-left, as for tanks); the 20 x 20 icon of the items atlas
--     centred on the tile, pulse frame from the sim tick. It is drawn in
--     the effects layer, ABOVE the forest canopy: it is the ONLY thing
--     allowed above the forest (F4).
--   * Shield: the 24 x 24 ring over every shielded player tank
--     (tank.shield > 0), at the tank's own pixel box. Part of the tanks
--     layer, so a tank under the canopy shows no ring. One batch: all rings
--     after all tank sprites.
--   * Grenade flash: a dither of exact palette pixels over the battlefield
--     (a repeating 2 x 2 image drawn through a larger quad: no scale),
--     built up front by `warm`.

local atlas = require("src.render.atlas")
local palette = require("src.render.palette")
local progress_fx = require("src.render.progress_fx")
local pres = require("config.presentation")
local layout = require("src.render.layout")

local M = {}

local ITEMS = atlas.ITEMS

-- Icon inset inside the 24 px tile (20 px icon, 2 px each side).
M.ICON_INSET = 2

-- The power-up's canvas box { x, y, w, h, kind, frame } or nil (reused
-- table `out`, so a frame allocates nothing).
function M.powerup_box(out, w, fx0, fy0, flash)
  local prog = w.prog
  local pu = prog and prog.powerup
  if not pu then
    return nil
  end
  out.x = fx0 + layout.px(pu.x, pres.TILE_PX) + M.ICON_INSET
  out.y = fy0 + layout.px(pu.y, pres.TILE_PX) + M.ICON_INSET
  out.w, out.h = 20, 20
  out.kind = pu.kind
  out.frame = progress_fx.pulse_frame(w.tick, flash)
  return out
end

local function items_img(d)
  return d.silhouette and d.silhouette.items or atlas.image(ITEMS)
end

-- Draws the uncollected power-up (effects layer).
function M.draw_powerup(d)
  local pb = M.powerup_box(d.pu_box, d.w, d.fx0, d.fy0, d.p.fx.flash)
  if not pb then
    return
  end
  d.lg.draw(items_img(d), atlas.quad("powerup", pb.kind, "up", pb.frame, ITEMS), pb.x, pb.y)
end

-- Draws the shield rings of the shielded players (tanks layer, after every
-- tank sprite).
function M.draw_shields(d)
  local img
  local frame = progress_fx.shield_frame(d.w.tick, d.p.fx.flash)
  for _, t in ipairs(d.view.tanks) do
    if t.shield and t.shield > 0 then
      img = img or items_img(d)
      d.lg.draw(img, atlas.quad("shield", "ring", "up", frame, ITEMS), t.x, t.y)
    end
  end
end

-- The erase pass (shade mask, blend subtract): the silhouettes of the shield
-- rings and of the power-up, back to back so they are one batch. Order does
-- not matter under subtract, so this replaces their draws inside the tanks
-- and effects layers (src/render/arena_view.lua), where an `items` run would
-- be split by the other silhouettes between them.
function M.draw_erase(d)
  M.draw_shields(d)
  M.draw_powerup(d)
end

-- Dither pattern images of the grenade flash: patterns[look] = { image,
-- quad }. The texels carry the exact palette colour (white or steel5), so
-- the draw is at colour (1, 1, 1, 1) like every world-canvas draw.
local patterns

local function pattern(lg, pal, colour, on)
  local c = pal.rgb[colour]
  local data = love.image.newImageData(2, 2)
  for _, p in ipairs(on) do
    data:setPixel(p[1], p[2], c[1] / 255, c[2] / 255, c[3] / 255, 1)
  end
  local img = lg.newImage(data, { dpiscale = 1 })
  img:setFilter("nearest", "nearest")
  img:setWrap("repeat", "repeat")
  return { img, lg.newQuad(0, 0, pres.FIELD_PX, pres.FIELD_PX, 2, 2) }
end

-- Builds the grenade flash patterns (once per presentation load; a stage
-- keeps its texture memory constant, G4 C7).
function M.warm(lg)
  if patterns then
    return
  end
  local pal = palette.get()
  patterns = {
    half = pattern(lg, pal, "white", { { 0, 0 }, { 1, 1 } }),
    quarter = pattern(lg, pal, "white", { { 0, 0 } }),
    dim = pattern(lg, pal, "steel5", { { 0, 0 } }),
  }
end

-- What a pattern image + quad shows (tests: the recording graphics stub):
-- { atlas = "grenade_flash", name = look }, or nil.
function M.describe(image, quad)
  for look, pt in pairs(patterns or {}) do
    if pt[1] == image and pt[2] == quad then
      return { atlas = "grenade_flash", name = look }
    end
  end
  return nil
end

-- Draws the field-wide grenade flash (effects layer; not in the shade
-- erase pass).
function M.draw_grenade_flash(d)
  local left = d.p.grenade_left
  if left <= 0 or d.silhouette then
    return
  end
  local look = progress_fx.grenade_look(left, d.p.fx.flash)
  if not look then
    return
  end
  M.warm(d.lg)
  local pt = patterns[look]
  d.lg.draw(pt[1], pt[2], d.fx0, d.fy0)
end

-- Builds every image this module needs (stage load).
function M.prepare(lg)
  M.warm(lg)
end

function M.reset()
  patterns = nil
end

return M
