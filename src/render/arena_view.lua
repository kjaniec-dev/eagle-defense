-- Arena frame (G3_PLAN §7.1, §7.2; clarifications C2, C3, C5): the ordered
-- pass graph of one frame, shader-off path (R2). GLSL lighting, bloom and
-- CRT are R3 and plug into src/render/post.lua.
--
--   world canvas 640 x 360 (DPI 1)  every pixel an exact palette colour:
--     ground    backdrop, field frame, terrain cache (src/render/terrain_view)
--               and the animated layer (water, foam, ice glints)
--     decals    rubble and scorch marks (own palette group, fading by dither)
--     shadows   tank drop shadows as a fixed void checkerboard (shader-off, C2)
--     tanks     R1 sprites, track frames, dummy hit flashes; G5: carrier
--               flash and Clock tint (derived tint images), shield rings
--     bullets   projectile sprites and trails
--     fx_below  particles that are not clear of the forest (C3)
--     forest    the canopy (above tanks and bullets, G2-D5)
--     effects   particles clear of the forest; blocked-respawn markers;
--               G5: the uncollected power-up (the only thing above the
--               forest) and the grenade flash
--     bullets_over  projectiles again, over the effects, on non-forest
--               cells only (T3: no effect hides a visible projectile)
--   post        one plain blit of the world into screen.canvas (`replace`)
--   hud         the production HUD (src/ui/hud.lua), drawn after post-FX so
--               effects never cover it (ART_DIRECTION §2.4)
--   debug       the debug strip and the F5 tuning editor (debug only)
--
-- It reads the world and the presentation state; it never writes the world
-- (tests/app/presentation_purity_spec.lua, tools/check_render_purity.lua).
-- The only state it advances is the terrain cache (a derived renderer cache,
-- C8). Every sprite is drawn at integer pixels, with no rotation or scale,
-- at colour (1, 1, 1, 1), so each texel lands unchanged.

local pres = require("config.presentation")
local layout = require("src.render.layout")
local atlas = require("src.render.atlas")
local anim = require("src.render.anim")
local fx = require("src.render.fx")
local palette = require("src.render.palette")
local terrain_view = require("src.render.terrain_view")
local post_mod = require("src.render.post")
local hud = require("src.ui.hud")
local conceal = require("src.render.conceal")
local lights = require("src.render.lights")
local lighting = require("config.lighting")
local terrain_codes = require("src.sim.terrain")
local skin_flash = require("src.render.skin_flash")
local items_view = require("src.render.items_view")
local progress_fx = require("src.render.progress_fx")
local rules_mod = require("src.sim.rules")

local M = {}

local world_canvas, post, last_terrain
local forest_for, forest_mesh -- the forest mesh of one presentation state
local skins_for -- the presentation state whose skin flashes were built
local post_opts = {} -- post stack options (fault injection), set by the app
local pu_box = {} -- reusable canvas box of the power-up (G5)
local lit_tanks = {} -- reusable view of the tanks that can emit light (G5)

local FX = atlas.FX

-- Sprite, variant and direction per tank (R1 sprites): players are the
-- Lancer in their slot's colours, G4 enemies their archetype's sprite
-- (Bastion in its armor stage by hit points), the turret dummy the
-- emplacement, the target dummy the target, or its skin (`skins`: tank id
-- -> { sprite, variant }, presentation state; G3 showcase) facing the
-- dummy's facing.
local function tank_sprite(t, skins)
  if t.kind == "player" then
    return "lancer", t.slot == 1 and "p1" or "p2", t.facing
  elseif t.kind == "enemy" then
    local name = pres.ENEMY_SPRITES[t.archetype]
    if name == "bastion" then
      return name, pres.ARMOR_STAGES[t.hp] or "s1", t.facing
    end
    return name, "enemy", t.facing
  elseif t.kind == "turret" then
    return "emplacement", "neutral", t.facing
  end
  local skin = skins and skins[t.id]
  if skin then
    return skin.sprite, skin.variant, t.facing
  end
  return "target", "neutral", "up"
end
M.tank_sprite = tank_sprite

-- Both player slots' { sprite, variant } (the stun tint is built for each).
function M.player_sprites()
  return { { "lancer", "p1" }, { "lancer", "p2" } }
end

-- Every { sprite, variant } a G4 enemy can be drawn with: the archetype
-- sprites and every Bastion armor stage, in a fixed order.
function M.enemy_sprites()
  local out = {}
  for _, a in ipairs({ "basic", "fast", "power", "armor" }) do
    local name = pres.ENEMY_SPRITES[a]
    if name == "bastion" then
      for hp = 4, 1, -1 do
        out[#out + 1] = { name, pres.ARMOR_STAGES[hp] }
      end
    else
      out[#out + 1] = { name, "enemy" }
    end
  end
  return out
end

local function fxquad(name, variant, frame)
  return atlas.quad(name, variant, "up", frame, FX)
end

-- The atlas images a painter draws with: the real atlases, or, while the
-- post stack erases the shade mask under everything drawn above the
-- shadows (d.silhouette, R3), silhouette copies with the same layout
-- (R = 1 where a texel is opaque).
local function units_img(d)
  return d.silhouette and d.silhouette.units or atlas.image()
end
local function fx_img(d)
  return d.silhouette and d.silhouette.fx or atlas.image(FX)
end

-- Layer painters, called in layout.LAYERS order with the draw context
-- { lg, st, w, p (presentation), view, fx0, fy0, fs }.
M.PAINTERS = {}

function M.PAINTERS.ground(d)
  local lg = d.lg
  palette.set(lg, "void")
  lg.rectangle("fill", 0, 0, pres.CANVAS_W, pres.CANVAS_H)
  -- field frame: a bevelled steel rim around the battlefield
  local x0, y0, s = d.fx0, d.fy0, d.fs
  palette.set(lg, "metal3")
  lg.rectangle("fill", x0 - 3, y0 - 3, s + 6, s + 6)
  palette.set(lg, "metal4")
  lg.rectangle("fill", x0 - 3, y0 - 3, s + 5, 1)
  lg.rectangle("fill", x0 - 3, y0 - 3, 1, s + 5)
  palette.set(lg, "ink")
  lg.rectangle("fill", x0 - 1, y0 - 1, s + 2, s + 2)
  lg.setColor(1, 1, 1, 1)
  local tv = d.p.terrain
  terrain_view.sync(tv, lg, d.w.cells)
  terrain_view.draw_static(tv, lg, x0, y0)
  local warn
  if d.w.prog then
    -- G5 F4: the shovel warning blink, only over steel enclosure cells
    warn = progress_fx.shovel_warning(
      d.p.warn,
      d.w.prog.shovel,
      d.w.tuning.shovel_warning_ticks,
      d.w.tick,
      d.p.fx.flash
    )
  end
  terrain_view.draw_animated(tv, lg, d.w.cells, d.w.tick, x0, y0, warn, d.p.fx.flash)
end

function M.PAINTERS.decals(d)
  local lg = d.lg
  local profile = d.p.terrain.profile
  local timg = atlas.image(profile.terrain)
  for _, dc in ipairs(d.p.fx.decals) do
    if dc.on then
      local stages = 3
      local frame = fx.decal_frame(dc, stages)
      lg.draw(
        timg,
        atlas.quad(dc.sprite, profile.variant, "up", frame, profile.terrain),
        d.fx0 + dc.x,
        d.fy0 + dc.y
      )
    end
  end
end

-- Canvas rectangle of the cells a field-pixel box overlaps, when the box is
-- fully hidden in the forest (C3, T2), else nil. Drawing a hidden source's
-- shadow, sprite overhang or trail clipped to it never puts a pixel on a
-- cell that is not forest.
local function hidden_clip(d, x, y, w, h)
  if conceal.classify(d.w.cells, x, y, w, h) ~= "hidden" then
    return nil
  end
  local C = conceal.CELL
  local c0, r0 = math.floor(x / C), math.floor(y / C)
  local c1, r1 = math.floor((x + w - 1) / C), math.floor((y + h - 1) / C)
  return d.fx0 + c0 * C, d.fy0 + r0 * C, (c1 - c0 + 1) * C, (r1 - r0 + 1) * C
end
M.hidden_clip = hidden_clip

function M.PAINTERS.shadows(d)
  -- with the lit path the shadows go into the shade mask instead (C2)
  if post_mod.lights_active(post, d.settings) then
    return
  end
  local lg, img = d.lg, atlas.image(FX)
  for _, t in ipairs(d.view.tanks) do
    local name, _, dir = tank_sprite(t, d.p.skins)
    local x, y = t.x + 2, t.y + 2
    local cx, cy, cw, ch = hidden_clip(d, t.x - d.fx0, t.y - d.fy0, t.size, t.size)
    if cx then
      lg.setScissor(cx, cy, cw, ch)
    end
    lg.draw(img, fxquad("shadow_" .. name, dir, (x + y) % 2 + 1), x, y)
    if cx then
      lg.setScissor()
    end
  end
end

-- Decor sprites (presentation state, canvas pixels): the showcase's HQ
-- emblem over its X test block, and a stage's HQ (intact or destroyed,
-- src/render/presentation.lua). Drawn first in the tanks layer; no tank
-- can overlap the box it covers.
local function draw_decor(d, units)
  for _, dc in ipairs(d.p.decor or {}) do
    d.lg.draw(units, atlas.quad(dc.sprite, dc.variant, "up", 1), dc.x, dc.y)
  end
end

function M.PAINTERS.tanks(d)
  local lg = d.lg
  local units = units_img(d)
  local fimg = fx_img(d)
  draw_decor(d, units)
  local skins = d.p.skins
  local prog = d.w.prog
  local clock = prog and prog.clock or 0
  local flash = d.p.fx.flash
  for _, t in ipairs(d.view.tanks) do
    local name, variant, dir = tank_sprite(t, skins)
    local s = atlas.sprite(name)
    local x = t.x + math.floor((t.size - s.w) / 2)
    local y = t.y + math.floor((t.size - s.h) / 2)
    local hf = t.kind ~= "player" and fx.hitflash_frame(d.p.fx, t.id)
    -- skins and G4 enemies have no hit flash in the frozen fx atlas
    local derived = t.kind == "enemy" or (skins and skins[t.id])
    local ramp = prog and progress_fx.tank_ramp(t, d.w.tick, flash, clock)
    if hf and derived and d.silhouette then
      -- a derived flash has the sprite's own silhouette
      local frame = anim.track_frame(d.p.anim, t.id, s.frames)
      lg.draw(units, atlas.quad(name, variant, dir, frame), x, y)
    elseif hf and derived then
      -- derived at run time from the frozen units atlas (skin_flash)
      local img, q = skin_flash.quad(name, variant, dir, hf)
      lg.draw(img, q, x, y)
    elseif hf then
      lg.draw(fimg, fxquad("hitflash_" .. name, dir, hf), x, y)
    elseif ramp and not d.silhouette then
      -- G5: a carrier's flash or the Clock's ice tint, derived from the
      -- frozen units sprite, with the live track frame. It is part of the
      -- tank's own layer: under the forest canopy it shows nothing.
      local frame = anim.track_frame(d.p.anim, t.id, s.frames)
      local img, q = skin_flash.tint_quad(name, variant, dir, ramp, frame)
      lg.draw(img, q, x, y)
    else
      local frame = anim.track_frame(d.p.anim, t.id, s.frames)
      lg.draw(units, atlas.quad(name, variant, dir, frame), x, y)
    end
  end
  if prog and not d.silhouette then
    -- (the erase pass draws every items silhouette in one run, after its
    -- layers: items_view.draw_erase)
    items_view.draw_shields(d)
  end
end

-- Projectile variant: G4 enemy shots by the shooter's archetype
-- (config/presentation ENEMY_BULLETS, C3), turret shots "enemy"; player
-- shots by speed and power (level 3 power shots break steel).
local function bullet_variant(b, tu)
  if b.faction ~= "player" then
    return b.archetype and pres.ENEMY_BULLETS[b.archetype] or "enemy"
  elseif b.power then
    return "power"
  elseif b.speed >= tu.bullet_speed_fast then
    return "fast"
  end
  return "player"
end
M.bullet_variant = bullet_variant

-- Projectile sprite and trail positions around the sim box (3 x 3 px at
-- 24 px tiles): the 4 x 6 sprite is centred on the box (long axis along
-- travel), the 2 x 3 trail sits right behind it.
function M.bullet_geometry(b)
  local bx, by = b.x, b.y
  if b.dir == "up" then
    return "bullet_v", 1, bx - 1, by - 2, "trail_v", 1, bx, by + 4
  elseif b.dir == "down" then
    return "bullet_v", 2, bx - 1, by - 1, "trail_v", 3, bx, by - 4
  elseif b.dir == "left" then
    return "bullet_h", 1, bx - 2, by - 1, "trail_h", 1, bx + 4, by
  end
  return "bullet_h", 2, bx - 1, by - 1, "trail_h", 3, bx - 4, by
end

-- Draws projectile i (sprite and trail). A projectile fully hidden in the
-- forest is clipped to its own forest cells, so its trail and sprite
-- overhang never show past the canopy (T2); the canopy's see-through edge
-- band still shows what lies under it (the fair edge hint).
local function draw_bullet(d, img, i, b, shimmer)
  local lg = d.lg
  -- shader check only (src/app/shader_check.lua): leave one projectile's
  -- sprite out while keeping its light, to measure what the frame shows
  if d.probe and d.probe.hide_bullet == b.id then
    return
  end
  local v = bullet_variant(d.w.bullets[i], d.w.tuning)
  local sname, sframe, sx, sy, tname, tframe, tx, ty = M.bullet_geometry(b)
  local cx, cy, cw, ch = hidden_clip(d, b.x - d.fx0, b.y - d.fy0, b.size, b.size)
  if cx then
    lg.setScissor(cx, cy, cw, ch)
  end
  lg.draw(img, fxquad(tname, v, tframe + shimmer), tx, ty)
  lg.draw(img, fxquad(sname, v, sframe), sx, sy)
  if cx then
    lg.setScissor()
  end
end

function M.PAINTERS.bullets(d)
  local img = fx_img(d)
  local shimmer = d.w.tick % 2
  for i, b in ipairs(d.view.bullets) do
    draw_bullet(d, img, i, b, shimmer)
  end
end

-- Canvas rectangle covering a projectile's sprite and trail.
function M.bullet_bounds(b)
  local sname, _, sx, sy, tname, _, tx, ty = M.bullet_geometry(b)
  local sw, sh = sname == "bullet_v" and 4 or 6, sname == "bullet_v" and 6 or 4
  local tw, th = tname == "trail_v" and 2 or 3, tname == "trail_v" and 3 or 2
  local x0, y0 = math.min(sx, tx), math.min(sy, ty)
  local x1, y1 = math.max(sx + sw, tx + tw), math.max(sy + sh, ty + th)
  return x0, y0, x1 - x0, y1 - y0
end

-- T3: every projectile that is not fully hidden is drawn again over the
-- effects. Where its sprite and trail touch a forest cell, it is drawn per
-- non-forest cell under a scissor, so it never covers a canopy pixel.
function M.PAINTERS.bullets_over(d)
  if d.probe and d.probe.no_bullets_over then
    return -- shader check only: the non-vacuity run of the occlusion test
  end
  local lg, img = d.lg, fx_img(d)
  local shimmer = d.w.tick % 2
  local cells, C, N = d.w.cells, conceal.CELL, conceal.N
  for i, b in ipairs(d.view.bullets) do
    local bx, by = b.x - d.fx0, b.y - d.fy0
    if conceal.classify(cells, bx, by, b.size, b.size) ~= "hidden" then
      local x, y, w, h = M.bullet_bounds(b)
      local fx_, fy_ = x - d.fx0, y - d.fy0
      if conceal.classify(cells, fx_, fy_, w, h) == "visible" then
        draw_bullet(d, img, i, b, shimmer)
      else
        local v = bullet_variant(d.w.bullets[i], d.w.tuning)
        local sname, sframe, sx, sy, tname, tframe, tx, ty = M.bullet_geometry(b)
        for r = math.floor(fy_ / C), math.floor((fy_ + h - 1) / C) do
          for c = math.floor(fx_ / C), math.floor((fx_ + w - 1) / C) do
            local inside = c >= 0 and r >= 0 and c < N and r < N
            local probed = d.probe and d.probe.hide_bullet == b.id
            if
              not probed
              and (not inside or conceal.classify(cells, c * C, r * C, C, C) == "visible")
            then
              lg.setScissor(d.fx0 + c * C, d.fy0 + r * C, C, C)
              lg.draw(img, fxquad(tname, v, tframe + shimmer), tx, ty)
              lg.draw(img, fxquad(sname, v, sframe), sx, sy)
            end
          end
        end
        lg.setScissor()
      end
    end
  end
end

-- Particles of one layer in fx.draw_pass order (debris under the fireball,
-- the explosion flash over it). Frames come from fx.draw_frame, so the
-- current flash mode applies to effects already running (T1).
local function draw_particles(d, layer)
  local lg, img, st = d.lg, fx_img(d), d.p.fx
  for pass = 1, fx.PASSES do
    for _, p in ipairs(st.pool) do
      if p.on and p.layer == layer and fx.draw_pass(p) == pass then
        local f = fx.draw_frame(st, p)
        if f then
          local x, y = fx.position(p)
          lg.draw(img, fxquad(p.sprite, p.variant, f), d.fx0 + x, d.fy0 + y)
        end
      end
    end
  end
end

-- Blocked-respawn markers and the pending enemy spawn marker (stages) of
-- one layer (fx.lua classifies their boxes).
local function draw_markers(d, layer)
  local lg, img = d.lg, fx_img(d)
  local frame = fx.marker_frame(d.p.fx, d.w.tick)
  for _, t in ipairs(d.w.tanks) do
    if d.p.fx.blocked[t.id] == layer then
      local x = d.fx0 + layout.px(t.spawn_x, pres.TILE_PX) - 2
      local y = d.fy0 + layout.px(t.spawn_y, pres.TILE_PX) - 2
      lg.draw(img, fxquad("spawn_mark", "classic", frame), x, y)
    end
  end
  local em = d.p.fx.enemy_marker
  if em and em.on and em.layer == layer then
    lg.draw(img, fxquad("spawn_mark", "classic", frame), d.fx0 + em.x - 2, d.fy0 + em.y - 2)
  end
end

function M.PAINTERS.fx_below(d)
  draw_particles(d, "below")
  draw_markers(d, "below")
end

function M.PAINTERS.forest(d)
  terrain_view.draw_canopy(d.p.terrain, d.lg, d.fx0, d.fy0)
end

function M.PAINTERS.effects(d)
  if d.w.prog then
    -- G5 (F4): the power-up is the one thing drawn above the canopy
    if not d.silhouette then
      items_view.draw_powerup(d)
    end
    items_view.draw_grenade_flash(d)
  end
  draw_particles(d, "above")
  draw_markers(d, "above")
end

-- Drop-shadow masks into the shade canvas (lit path): the same boxes as
-- the shader-off shadows; a tank fully hidden in the forest casts none
-- (the post stack also zeroes every forest cell of the shade mask).
local function draw_shade(d)
  local lg = d.lg
  local fxdata = d.fxdata
  local meta = atlas.get(FX).meta
  for _, t in ipairs(d.view.tanks) do
    if conceal.classify(d.w.cells, t.x - d.fx0, t.y - d.fy0, t.size, t.size) ~= "hidden" then
      local name, _, dir = tank_sprite(t, d.p.skins)
      local mask = post_mod.shadow_mask(post, lg, fxdata, meta, "shadow_" .. name, dir)
      lg.draw(mask, t.x + 2, t.y + 2)
    end
  end
end

-- Light and emissive sources of this frame (src/render/lights.lua).
local function collect_lights(d)
  local bullets = d.light_bullets
  local n = 0
  for i, b in ipairs(d.view.bullets) do
    n = i
    local e = bullets[i]
    if not e then
      e = {}
      bullets[i] = e
    end
    e.x, e.y, e.size = b.x, b.y, b.size
    e.variant = M.bullet_variant(d.w.bullets[i], d.w.tuning)
  end
  for i = #bullets, n + 1, -1 do
    bullets[i] = nil
  end
  local s = d.settings
  local tanks, pu = nil, nil
  if d.w.prog then
    -- G5: carriers and shielded tanks (concealed by their own box) and the
    -- power-up (never concealed)
    local m = 0
    for _, t in ipairs(d.view.tanks) do
      if t.carrier or (t.shield and t.shield > 0) then
        m = m + 1
        lit_tanks[m] = t
      end
    end
    for i = #lit_tanks, m + 1, -1 do
      lit_tanks[i] = nil
    end
    tanks = lit_tanks
    pu = items_view.powerup_box(d.pu_box, d.w, d.fx0, d.fy0, d.p.fx.flash)
  end
  return lights.collect(post.ls, {
    tanks = tanks,
    powerup = pu,
    cells = d.w.cells,
    fx0 = d.fx0,
    fy0 = d.fy0,
    bullets = bullets,
    fx = d.p.fx,
    decor = d.p.decor,
    fixtures = d.p.terrain.fixtures,
    fixture = d.p.terrain.profile.fixtures and d.p.lighting.fixture,
    fixture_kind = d.p.terrain.profile.fixtures and d.p.terrain.profile.fixtures.sprite,
    tick = d.w.tick,
    flash = d.p.fx.flash,
    preset = lighting.presets[s.preset] or lighting.presets[lighting.default],
    sources = lighting.sources,
    bloom = s.bloom,
  })
end

local light_bullets = {}

-- The light-emitting effects (lights.LIT_SPRITES) as silhouettes into the
-- light canvas, which the post stack has scaled by 0.5: each is drawn at
-- four half-pixel offsets, so every light texel whose 2 x 2 block holds
-- one of the effect's pixels is covered (the union; blend darken or
-- lighten).
-- Smoke, sparks and debris are not light sources and are lit normally.
function M.draw_unlit(d, img)
  local lg, st = d.lg, d.p.fx
  for _, p in ipairs(st.pool) do
    -- A hidden source can still have a below-canopy visual. Neutralising
    -- its light texels would reveal that silhouette at negative ambient.
    if p.on and not p.concealed and lights.LIT_SPRITES[p.sprite] and p.layer ~= "none" then
      local f = fx.draw_frame(st, p)
      if f then
        local x, y = fx.position(p)
        local q = fxquad(p.sprite, p.variant, f)
        -- light texel T samples sprite texel 2T + 1 - x - o: the offsets
        -- o = +-0.5 put the samples at the centres of both covered texels
        -- (o = 0 / 1 would sample on texel edges, numerically fragile)
        x, y = d.fx0 + x, d.fy0 + y
        lg.draw(img, q, x - 0.5, y - 0.5)
        lg.draw(img, q, x + 0.5, y - 0.5)
        lg.draw(img, q, x - 0.5, y + 0.5)
        lg.draw(img, q, x + 0.5, y + 0.5)
      end
    end
  end
end

-- World layers above "shadows" (layout.LAYERS) whose pixels the shade mask
-- must never darken; the canopy is covered by the forest-cell zeroing.
M.ERASE_LAYERS = { "tanks", "bullets", "fx_below", "effects", "bullets_over" }

function M.PAINTERS.post(d)
  local lg = d.lg
  local s = d.settings
  if d.p.skins and skins_for ~= d.p then
    -- every skin flash of this arena up front, in every post mode, so the
    -- texture memory of a running game never changes (C7)
    skins_for = d.p
    for _, t in ipairs(d.w.tanks) do
      if d.p.skins[t.id] then
        local _, variant = tank_sprite(t, d.p.skins)
        skin_flash.get(d.p.skins[t.id].sprite, variant)
      end
    end
    -- a stage: the flash of every enemy sprite and armor stage, before the
    -- first enemy appears (G4 C6: constant texture memory)
    if d.w.mode == "campaign" then
      for _, sv in ipairs(M.enemy_sprites()) do
        skin_flash.get(sv[1], sv[2])
        if d.w.prog then
          -- G5: the carrier and Clock tint images, up front as well
          skin_flash.get_tint(sv[1], sv[2])
        end
      end
    end
    if rules_mod.has_stun(d.w.rules) then
      -- G6: the stun tint of both player slots, up front as well
      for _, sv in ipairs(M.player_sprites()) do
        skin_flash.get_tint(sv[1], sv[2])
      end
    end
    if d.w.prog then
      items_view.prepare(d.lg)
    end
  end
  if not s.lights and not s.bloom then
    lg.setCanvas(d.screen_canvas)
    post_mod.present(post, lg, world_canvas, d.shake_x, d.shake_y)
    return
  end
  if not d.fxdata then
    d.fxdata = M.fx_imagedata()
  end
  if forest_for ~= d.p then
    -- per arena load: the forest mesh, and every shade mask and skin flash
    -- this arena can need, so texture memory stays constant in play (C7)
    forest_for = d.p
    forest_mesh =
      post_mod.forest_mesh(lg, d.w.cells, terrain_codes.CODE.forest, conceal.N, conceal.CELL)
    local meta = atlas.get(FX).meta
    local names = {}
    for _, t in ipairs(d.w.tanks) do
      names[#names + 1] = (tank_sprite(t, d.p.skins))
    end
    if d.w.mode == "campaign" then
      -- every enemy sprite and both player slots: enemies spawn later and
      -- P2 may be absent at load (G4 C6: constant texture memory)
      names[#names + 1] = "lancer"
      for _, sv in ipairs(M.enemy_sprites()) do
        names[#names + 1] = sv[1]
      end
    end
    for _, name in ipairs(names) do
      local rects = meta.sprites["shadow_" .. name].rects
      for _, dir in ipairs({ "up", "right", "down", "left" }) do
        if rects[dir] then
          post_mod.shadow_mask(post, lg, d.fxdata, meta, "shadow_" .. name, dir)
        end
      end
    end
  end
  d.light_bullets = light_bullets
  local ls = collect_lights(d)
  post_mod.render(post, lg, {
    world = world_canvas,
    screen_canvas = d.screen_canvas,
    offset_x = d.shake_x,
    offset_y = d.shake_y,
    settings = s,
    lighting = d.p.lighting,
    flash = d.p.fx.flash,
    ls = ls,
    forest = forest_mesh,
    draw_shadows = function()
      draw_shade(d)
    end,
    -- everything drawn above the shadows in the world (tanks, the HQ decor,
    -- projectiles, particles, markers) is never shaded: the same painters
    -- redraw it with silhouette images under blend subtract
    erase = function()
      d.silhouette = post_mod.silhouettes(post, lg)
      for _, name in ipairs(M.ERASE_LAYERS) do
        M.PAINTERS[name](d)
      end
      if d.w.prog then
        -- the shield rings and the power-up silhouettes together: one batch
        -- (blend subtract does not depend on the draw order)
        items_view.draw_erase(d)
      end
      d.silhouette = nil
    end,
    -- effects that emit light keep their own colours: the light under them
    -- is neutral (src/render/post.lua; silhouette images)
    unlit = function(_, kind)
      M.draw_unlit(d, post_mod.silhouettes(post, lg)[kind])
    end,
  })
end

local fx_imagedata
-- The fx atlas pixels (shade masks are derived from its shadow sprites).
function M.fx_imagedata()
  if not fx_imagedata then
    fx_imagedata = love.image.newImageData(atlas.get(FX).meta.image)
  end
  return fx_imagedata
end

function M.PAINTERS.hud(d)
  hud.draw(d.lg, d.st)
end

function M.PAINTERS.debug(d)
  hud.draw_debug(d.lg, d.st)
end

local function ensure_canvas(lg)
  if not world_canvas then
    world_canvas = lg.newCanvas(pres.CANVAS_W, pres.CANVAS_H, { dpiscale = 1 })
    world_canvas:setFilter("nearest", "nearest")
    post = post_mod.new(post_opts)
  end
end

function M.prepare(lg, settings)
  ensure_canvas(lg)
  if settings.lights ~= false or settings.bloom then
    post_mod.prepare(post, lg)
  end
end

-- The draw context of one frame (layer painters receive it). Creates the
-- world canvas on first use. Tests call painters with it one layer at a
-- time.
function M.context(st)
  local lg = love.graphics
  ensure_canvas(lg)
  local w = st.world
  local view = layout.build(w, pres.TILE_PX, pres.FIELD_X, pres.FIELD_Y)
  if st.motion_alpha and st.pres.motion then
    require("src.render.interpolation").place(
      st.pres.motion,
      view.tanks,
      w.cells,
      st.motion_alpha,
      pres.TILE_PX,
      pres.FIELD_X,
      pres.FIELD_Y
    )
  end
  local sx, sy = 0, 0
  if st.shake and st.pres.shake_until and w.tick < st.pres.shake_until then
    sx, sy = w.tick % 2 == 0 and -2 or 2, w.tick % 3 - 1
  end
  return {
    settings = st.post or M.DEFAULT_SETTINGS,
    probe = st.probe,
    lg = lg,
    st = st,
    w = w,
    p = st.pres,
    view = view,
    shake_x = sx,
    shake_y = sy,
    fx0 = pres.FIELD_X,
    fy0 = pres.FIELD_Y,
    fs = pres.FIELD_PX,
    pu_box = pu_box,
    screen_canvas = lg.getCanvas(),
  }
end

function M.draw(st)
  local lg = love.graphics
  local d = M.context(st)
  last_terrain = st.pres.terrain
  -- terrain cache first, then the world canvas (one switch fewer, C7)
  terrain_view.sync(st.pres.terrain, lg, st.world.cells, true)
  lg.setCanvas(world_canvas)
  lg.setColor(1, 1, 1, 1)
  for _, name in ipairs(layout.LAYERS) do
    lg.setColor(1, 1, 1, 1)
    M.PAINTERS[name](d)
  end
  lg.setColor(1, 1, 1, 1)
end

-- The world canvas and the passes the post stack executed last frame
-- (render checks and tests).
function M.world_canvas()
  return world_canvas
end

-- Every internal pixel-art canvas of the last frame with its expected size
-- in texels (the smoke audits DPI 1 and the texel size, TECHNICAL_DESIGN §2).
function M.internal_canvases()
  local list = {}
  if world_canvas then
    list[#list + 1] = { "world", world_canvas, pres.CANVAS_W, pres.CANVAS_H }
  end
  local tv = last_terrain
  if tv and tv.canvas then
    list[#list + 1] = { "terrain", tv.canvas, pres.FIELD_PX, pres.FIELD_PX }
    list[#list + 1] = { "canopy", tv.canopy, pres.FIELD_PX, pres.FIELD_PX }
  end
  for _, c in ipairs(post_mod.canvases(post)) do
    list[#list + 1] = c
  end
  return list
end

function M.post_report()
  return post and post.executed or {}
end

-- Requested passes that could not run last frame (C5: a failure in a
-- shader-on run), and the shader compile errors.
function M.post_fallbacks()
  return post and post.fallbacks or {}
end

function M.post_state()
  return post
end

-- Post stack options for the next M.reset() / first frame: { faults =
-- { <shader> = true } } (debug fault injection, --fault=bad-shader:<name>).
function M.configure(opts)
  post_opts = opts or {}
end

-- Default post settings when the state does not carry any (tests).
M.DEFAULT_SETTINGS = { lights = false, bloom = false, crt = false, preset = lighting.default }

-- Drops the cached canvases, atlases and palette (tests that swap the
-- graphics backend).
function M.reset()
  world_canvas, post, last_terrain = nil, nil, nil
  forest_for, forest_mesh, fx_imagedata, skins_for = nil, nil, nil, nil
  atlas.reset()
  skin_flash.reset()
  items_view.reset()
  palette.reset()
  hud.reset()
end

return M
