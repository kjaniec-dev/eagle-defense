-- G3 R2 review sheets and animation previews (CPU, palette-indexed). The
-- scenes are composed from the built atlases with the runtime's own pure
-- modules: the terrain plan (src/render/terrain_plan via
-- tools/lib/terrainsheet) and the effects state (src/render/fx, fed with
-- the sim events the game would drain), so the previews show the exact
-- frames the game draws for those events (minus the GPU; the in-game
-- captures show the real app). tools/build_sprites --r2 writes them.

local spritec = require("tools.lib.spritec")
local terrainsheet = require("tools.lib.terrainsheet")
local pixfont = require("tools.lib.pixfont")
local fx = require("src.render.fx")
local plan = require("src.render.terrain_plan")
local terrain = require("src.sim.terrain")

local M = {}

local C = terrain.CODE
local N = plan.N

local function field(fill)
  local cells = {}
  for i = 1, N * N do
    cells[i] = fill or C.empty
  end
  return cells
end

local function rect(cells, c0, r0, c1, r1, code)
  for r = r0, r1 do
    for c = c0, c1 do
      cells[r * N + c + 1] = code
    end
  end
end

local function copy(t)
  local o = {}
  for i, v in ipairs(t) do
    o[i] = v
  end
  return o
end

local function text(g, pal, s, x, y, color, face)
  pixfont.draw(function(px, py, col)
    if px >= 0 and py >= 0 and px < g.w and py < g.h then
      g.px[py * g.w + px + 1] = col
    end
  end, s:upper(), x, y, face or "small", { color = spritec.idx(pal, color) })
end

local function crop(src, x0, y0, w, h)
  local g = spritec.new_grid(w, h, 0)
  for y = 0, h - 1 do
    for x = 0, w - 1 do
      local sx, sy = x0 + x, y0 + y
      if sx >= 0 and sy >= 0 and sx < src.w and sy < src.h then
        g.px[y * w + x + 1] = src.px[sy * src.w + sx + 1]
      end
    end
  end
  return g
end

-- The demo field: every terrain type with its edges, and partial
-- destruction (initial `orig`, current `cells`).
function M.demo_field()
  local orig = field()
  rect(orig, 4, 4, 19, 11, C.brick) -- a 4 x 2 tile brick wall
  rect(orig, 4, 14, 11, 15, C.steel) -- a steel band (4 plates long)
  rect(orig, 4, 16, 11, 17, C.steel)
  rect(orig, 24, 4, 31, 11, C.block) -- a 2 x 2 tile block structure
  rect(orig, 26, 12, 27, 15, C.block)
  rect(orig, 36, 4, 47, 13, C.water) -- a pond with an island and a bay
  rect(orig, 40, 7, 41, 8, C.empty)
  rect(orig, 44, 12, 45, 13, C.empty)
  rect(orig, 4, 22, 19, 33, C.ice) -- an ice field with a wall on it
  rect(orig, 10, 22, 11, 25, C.brick)
  rect(orig, 26, 22, 41, 35, C.forest) -- a forest with a clearing
  rect(orig, 32, 27, 35, 30, C.empty)
  rect(orig, 4, 38, 47, 41, C.brick) -- a long wall for destruction
  local cells = copy(orig)
  -- partial destruction: brick strips of the tuned size (4 x 2 cells), a
  -- point-blank hole, single cells and a tunnel through the long wall
  rect(cells, 6, 4, 9, 5, C.empty)
  rect(cells, 14, 10, 17, 11, C.empty)
  rect(cells, 12, 6, 13, 7, C.empty)
  cells[8 * N + 5] = C.empty
  rect(cells, 10, 38, 13, 41, C.empty)
  rect(cells, 22, 38, 25, 39, C.empty)
  rect(cells, 34, 40, 37, 41, C.empty)
  cells[39 * N + 40] = C.empty
  rect(cells, 6, 14, 7, 15, C.empty) -- one steel plate gone
  return cells, orig
end

-- Terrain swatch sheet: the demo field (classification frame at tick 0).
function M.terrain_field(out, tick)
  local cells, orig = M.demo_field()
  return terrainsheet.field(out, cells, orig, tick or 0)
end

-- All 16 four-neighbour masks of a brick cell, in both modes: broken faces
-- (the neighbour was destroyed) and clean perimeter (never brick). Each
-- case is a 3 x 3-cell block (18 x 18 px) around the cell, on asphalt.
function M.masks(out)
  local pal = out.palette
  local idx = terrainsheet.index(out)
  local cell_px = 30 -- a 5 x 5-cell window
  local g =
    spritec.new_grid(16 * (cell_px + 6) + 70, 2 * (cell_px + 14) + 22, spritec.idx(pal, "void"))
  text(g, pal, "BRICK MASKS 0-15 (N=1 E=2 S=4 W=8): BROKEN FACE / CLEAN EDGE", 4, 4, "steel4")
  local order = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }
  for mode = 1, 2 do
    text(
      g,
      pal,
      mode == 1 and "BROKEN" or "CLEAN",
      4,
      22 + (mode - 1) * (cell_px + 14) + 12,
      "metal5"
    )
    for mask = 0, 15 do
      local orig = field()
      rect(orig, 18, 18, 22, 22, C.brick)
      local cells = copy(orig)
      for bit = 1, 4 do
        if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then
          local d = order[bit]
          local c, r = 20 + d[1], 20 + d[2]
          cells[r * N + c + 1] = C.empty
          if mode == 2 then
            orig[r * N + c + 1] = C.empty
          end
        end
      end
      local f = spritec.new_grid(plan.FIELD, plan.FIELD, 0)
      local ops = {}
      for r = 18, 22 do
        for c = 18, 22 do
          plan.static_ops(cells, orig, c, r, ops)
        end
      end
      terrainsheet.run(idx, ops, f, 0, 0)
      local x0 = 64 + mask * (cell_px + 6)
      local y0 = 22 + (mode - 1) * (cell_px + 14)
      spritec.blit(g, crop(f, 18 * 6, 18 * 6, cell_px, cell_px), x0, y0)
      text(g, pal, tostring(mask), x0 + 10, y0 + cell_px + 3, "metal4")
    end
  end
  return g
end

-- Projectiles: every variant and direction with its trail, on asphalt,
-- brick, steel, water, ice, forest edge and a scorch decal (1 px = 1 px).
function M.projectiles(out)
  local pal = out.palette
  local fxi = {}
  for _, im in ipairs(out.atlases.fx.images) do
    fxi[im.name .. "/" .. im.variant .. "/" .. (im.frame + 1)] = im.grid
  end
  local cells, orig = M.demo_field()
  local fieldg = terrainsheet.field(out, cells, orig, 0)
  local patches = {
    { "ASPHALT", 120, 270 },
    { "BRICK", 54, 24 },
    { "STEEL", 30, 96 },
    { "BLOCK", 150, 30 },
    { "WATER", 252, 54 },
    { "ICE", 60, 150 },
    { "FOREST", 156, 132 },
  }
  local variants = { "player", "fast", "power", "enemy" }
  local w = 54 + #patches * 34
  local g = spritec.new_grid(w, 22 + #variants * 30, spritec.idx(pal, "void"))
  text(g, pal, "PROJECTILES + TRAILS: UP RIGHT DOWN LEFT", 4, 4, "steel4")
  for vi, v in ipairs(variants) do
    local y0 = 18 + (vi - 1) * 30
    text(g, pal, v, 4, y0 + 10, "metal5")
    for pi, p in ipairs(patches) do
      local x0 = 54 + (pi - 1) * 34
      spritec.blit(g, crop(fieldg, p[2], p[3], 32, 28), x0, y0)
      -- the four directions at the runtime geometry (arena_view.bullet_geometry)
      local spots = {
        { "bullet_v", 1, 3, 4, "trail_v", 1, 4, 10 },
        { "bullet_h", 2, 14, 4, "trail_h", 3, 11, 5 },
        { "bullet_v", 2, 21, 13, "trail_v", 3, 22, 10 },
        { "bullet_h", 1, 6, 20, "trail_h", 1, 12, 21 },
      }
      for _, s in ipairs(spots) do
        spritec.blit(g, fxi[s[5] .. "/" .. v .. "/" .. s[6]], x0 + s[7], y0 + s[8])
        spritec.blit(g, fxi[s[1] .. "/" .. v .. "/" .. s[2]], x0 + s[3], y0 + s[4])
      end
    end
  end
  for pi, p in ipairs(patches) do
    text(g, pal, p[1], 54 + (pi - 1) * 34, 20 + #variants * 30 - 4, "metal4")
  end
  return g
end

-- A minimal read-only world for the effect previews: cells and tanks.
local function preview_world(cells, tanks)
  return { cells = cells, tanks = tanks or {}, bullets = {}, tick = 0 }
end

-- Renders one effects frame over a field crop: decals, particles below and
-- above (the forest canopy between them when `canopy`).
local function fx_frame(out, st, cells, orig, tick, x0, y0, w, h, extra)
  local idx = terrainsheet.index(out)
  local fxi = {}
  for _, im in ipairs(out.atlases.fx.images) do
    fxi[im.name .. "/" .. im.variant .. "/" .. (im.frame + 1)] = im.grid
  end
  local f = spritec.new_grid(plan.FIELD, plan.FIELD, 0)
  terrainsheet.run(idx, plan.all_static(cells, orig), f, 0, 0)
  terrainsheet.run(idx, plan.animated_ops(cells, tick), f, 0, 0)
  for _, d in ipairs(st.decals) do
    if d.on then
      local src = idx[d.sprite .. "/classic/" .. fx.decal_frame(d, 3)]
      spritec.blit(f, src, d.x, d.y)
    end
  end
  if extra then
    extra(f, fxi)
  end
  for _, layer in ipairs({ "below", "canopy", "above" }) do
    if layer == "canopy" then
      terrainsheet.run(idx, plan.canopy_ops(cells), f, 0, 0)
    else
      -- as src/render/arena_view.lua: the current flash mode picks the
      -- frame (fx.draw_frame), in fx.draw_pass order
      for pass = 1, fx.PASSES do
        for _, p in ipairs(st.pool) do
          if p.on and p.layer == layer and fx.draw_pass(p) == pass then
            local fr = fx.draw_frame(st, p)
            if fr then
              local x, y = fx.position(p)
              spritec.blit(f, fxi[p.sprite .. "/" .. p.variant .. "/" .. fr], x, y)
            end
          end
        end
      end
    end
  end
  return crop(f, x0, y0, w, h)
end

local function palette_row(g, pal)
  for i = 1, pal.count do
    g.px[i] = i
  end
  return g
end

-- Animation previews { name, frames, zoom, delay_num, delay_den }.
function M.animations(out)
  local pal = out.palette
  local anims = {}
  local cells, orig = M.demo_field()

  -- water and shores: the full 144-tick loop (crests 72, foam 48), every
  -- 3rd tick
  local frames = {}
  for t = 0, 141, 3 do
    local f = terrainsheet.field(out, cells, orig, t)
    frames[#frames + 1] = palette_row(crop(f, 210, 18, 90, 72), pal)
  end
  anims[#anims + 1] =
    { name = "r2-water", frames = frames, zoom = 4, delay_num = 3, delay_den = 60 }

  -- ice glints: one glint period, every 5th tick
  frames = {}
  local ice = field(C.ice)
  for t = 0, plan.GLINT_PERIOD - 1, 5 do
    local f = terrainsheet.field(out, ice, ice, t)
    frames[#frames + 1] = palette_row(crop(f, 0, 0, 96, 72), pal)
  end
  anims[#anims + 1] =
    { name = "r2-ice-glints", frames = frames, zoom = 4, delay_num = 5, delay_den = 60 }

  -- the tank explosion, every tick for 80 ticks (P1 hit on asphalt)
  local tank =
    { id = 1, kind = "player", slot = 1, x = 140 * 256 / 24, y = 270 * 256 / 24, present = false }
  local function run(name, events_at, x0, y0, w, h, ticks, flash, extra, switch)
    local st = fx.new(1, { flash = flash })
    local now = copy(cells)
    local world = preview_world(now, { tank })
    local list = {}
    for t = 1, ticks do
      world.tick = t
      -- the sim's destruction lands before the events are drained
      for _, e in ipairs(events_at[t] or {}) do
        if e.type == "terrain_destroyed" then
          for _, i in ipairs(e.cells) do
            now[i] = C.empty
          end
        end
      end
      fx.update(st, events_at[t] or {}, world)
      if switch and switch[t] then
        fx.set_flash(st, switch[t]) -- F10 while the effect is running (T1)
      end
      list[#list + 1] = palette_row(
        fx_frame(out, st, now, orig, t, x0, y0, w, h, extra and function(f, fxi)
          extra(f, fxi, t)
        end),
        pal
      )
    end
    anims[#anims + 1] = { name = name, frames = list, zoom = 4, delay_num = 1, delay_den = 60 }
  end
  local hit = {
    [2] = { { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 0, y = 0 } },
  }
  run("r2-explosion", hit, 112, 232, 80, 80, 90)
  run("r2-explosion-reduced-flash", hit, 112, 232, 80, 80, 90, "reduced")
  run("r2-explosion-flash-off", hit, 112, 232, 80, 80, 90, "off")
  -- flash control switched from full to off on the explosion's 2nd tick:
  -- the running flash disappears at once (T1)
  run("r2-explosion-switch-full-to-off", hit, 112, 232, 80, 80, 12, "full", nil, { [3] = "off" })

  -- impacts on the long wall: a shot from below knocks a brick strip out
  -- (debris, rubble), a second one hits the wall face; a bullet cancel
  local u = 256 / 24
  local function strip(c0, r0, c1, r1)
    local list = {}
    for r = r0, r1 do
      for c = c0, c1 do
        list[#list + 1] = r * N + c + 1
      end
    end
    return list
  end
  local impacts = {
    [2] = {
      { type = "bullet_hit_solid", kind = "solid", terrain = "brick", x = 108 * u, y = 252 * u },
      { type = "terrain_destroyed", terrain = "brick", bullet = 1, cells = strip(16, 40, 19, 41) },
    },
    [24] = {
      { type = "bullet_hit_solid", kind = "solid", terrain = "brick", x = 108 * u, y = 240 * u },
      { type = "terrain_destroyed", terrain = "brick", bullet = 2, cells = strip(16, 38, 19, 39) },
    },
    [40] = { { type = "bullet_cancel", a = 3, b = 4, x = 160 * u, y = 214 * u } },
  }
  run("r2-impacts-brick", impacts, 72, 196, 120, 72, 70)
  -- steel: a ricochet off a plate, then a level-3 shot removes the plate
  local steel = {
    [2] = {
      { type = "bullet_hit_solid", kind = "solid", terrain = "steel", x = 60 * u, y = 102 * u },
    },
    [20] = {
      { type = "bullet_hit_solid", kind = "solid", terrain = "steel", x = 54 * u, y = 102 * u },
      { type = "terrain_destroyed", terrain = "steel", bullet = 5, cells = strip(8, 16, 9, 17) },
    },
    [40] = { { type = "bullet_hit_solid", kind = "bound", x = 40 * u, y = 1 * u } },
  }
  run("r2-impacts-steel", steel, 12, 0, 84, 120, 60)

  -- respawn: the materialise effect around the Lancer at its spawn
  local units = {}
  for _, im in ipairs(out.atlases.units.images) do
    if im.name == "lancer" and im.variant == "p1" and im.dir == "up" and im.frame == 0 then
      units.lancer = im.grid
    end
  end
  run(
    "r2-respawn",
    { [2] = { { type = "tank_respawn", tank = 1, x = 120 * u, y = 270 * u } } },
    104,
    256,
    52,
    52,
    32,
    nil,
    function(f, _, t)
      if t >= 2 then
        spritec.blit(f, units.lancer, 120, 270)
      end
    end
  )

  -- muzzle flashes in four directions and a bullet cancel, per flash mode
  local shots = {
    [2] = {
      { type = "shot", tank = 1, bullet = 1, dir = "up", x = 140 * u, y = 280 * u },
      { type = "shot", tank = 1, bullet = 2, dir = "right", x = 170 * u, y = 290 * u },
      { type = "shot", tank = 1, bullet = 3, dir = "down", x = 200 * u, y = 280 * u },
      { type = "shot", tank = 1, bullet = 4, dir = "left", x = 230 * u, y = 290 * u },
    },
  }
  run("r2-muzzle", shots, 128, 268, 112, 32, 10)
  run("r2-muzzle-reduced-flash", shots, 128, 268, 112, 32, 10, "reduced")
  run("r2-muzzle-flash-off", shots, 128, 268, 112, 32, 10, "off")
  local cancel = { [2] = { { type = "bullet_cancel", a = 3, b = 4, x = 160 * u, y = 214 * u } } }
  run("r2-cancel", cancel, 144, 198, 32, 32, 16)
  run("r2-cancel-reduced-flash", cancel, 144, 198, 32, 32, 16, "reduced")
  run("r2-cancel-flash-off", cancel, 144, 198, 32, 32, 16, "off")
  return anims
end

return M
