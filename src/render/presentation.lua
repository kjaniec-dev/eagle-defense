-- Presentation state of one arena load (G3_PLAN §7.3, clarification C8):
-- the derived renderer caches and effect state, kept in presentation
-- state, never on the world table. Pure Lua: `update` runs once per
-- simulated tick from the arena state with that tick's drained events and
-- reads the world; `src/render/arena_view.lua` draws it.
--
--   fx       particles, decals, dummy hit flashes, blocked-respawn markers
--   anim     per-tank track phase (src/render/anim.lua)
--   terrain  the terrain view's dirty set and drawn-codes copy (the GPU
--            canvases are created lazily on the first draw)
--   stats    per-player HUD counters from events (shots, dummy hits, cells)
--   terrain_at_load  terrain type name -> cell count of the arena as loaded
--            (the HUD derives the environment label from it, R2-06; taken
--            once, so destruction never changes the label)
--   grenade_left  G5: ticks of the field-wide grenade flash still to show
--            (0 = none): set to progress_fx.GRENADE_TICKS by a
--            tank_destroyed { cause = "grenade" } event, counted down once
--            per tick; the look at each count and flash mode is
--            progress_fx.grenade_look
--   warn     G5: the reusable shovel-warning state the terrain view draws
--            from (progress_fx.shovel_warning writes it at draw time)
--   skins    tank id -> { sprite, variant } for skinned target dummies
--            (config/presentation.lua SKINS; G3 showcase)
--   decor    decor sprites in canvas pixels, { sprite, variant, x, y, w, h }
--            (config/presentation.lua DECOR; the showcase's HQ emblem, from
--            which a lighting pass can place the HQ beacon). A stage adds
--            its HQ from the world (G4): "intact", switched to "destroyed"
--            by the hq_destroyed event (the beacon goes out with it)

local fx = require("src.render.fx")
local anim = require("src.render.anim")
local terrain_view = require("src.render.terrain_view")
local env = require("src.render.env")
local terrain = require("src.sim.terrain")
local cfg = require("config.presentation")
local progress_fx = require("src.render.progress_fx")

local M = {}

-- Skins of an arena's dummies: tank id -> { sprite, variant }. Dummy i is
-- the i-th non-player tank (the level's `dummies` order). A skin configured
-- for anything but a target dummy is a configuration error: players are
-- never skinned, and the turret keeps the neutral emplacement.
function M.skins_for(world, skins)
  skins = skins or cfg.SKINS
  local by_index = skins[world.arena_name] or {}
  local out, n = {}, 0
  for _, t in ipairs(world.tanks) do
    if t.kind ~= "player" then
      n = n + 1
      local s = by_index[n]
      if s then
        assert(
          t.kind == "target",
          ("presentation: skin for dummy %d of %s, a %s"):format(n, world.arena_name, t.kind)
        )
        out[t.id] = { sprite = s.sprite, variant = s.variant }
      end
    end
  end
  assert(n >= #by_index, "presentation: more skins than dummies in " .. world.arena_name)
  return out
end

-- Decor of an arena in canvas pixels (1 tile = cfg.TILE_PX, from the
-- configured half-tile position).
function M.decor_for(arena_name, decor)
  decor = decor or cfg.DECOR
  local out = {}
  local half = cfg.TILE_PX / 2
  for i, d in ipairs(decor[arena_name] or {}) do
    out[i] = {
      sprite = d.sprite,
      variant = d.variant,
      x = cfg.FIELD_X + d.col * half,
      y = cfg.FIELD_Y + d.row * half,
      w = cfg.TILE_PX,
      h = cfg.TILE_PX,
    }
  end
  return out
end

-- The HQ decor of a stage world (G4_PLAN §8): its box in canvas pixels,
-- intact or destroyed as the world says. nil for arena worlds.
function M.hq_decor(world)
  local hq = world.hq
  if not hq then
    return nil
  end
  local tile = cfg.TILE_PX
  return {
    sprite = "hq",
    variant = hq.alive and "intact" or "destroyed",
    x = cfg.FIELD_X + math.floor(hq.x * tile / 256),
    y = cfg.FIELD_Y + math.floor(hq.y * tile / 256),
    w = tile,
    h = tile,
    hq = true,
  }
end

-- Terrain type name -> number of cells of that type (read only).
function M.terrain_census(cells)
  local census = {}
  for i = 1, #cells do
    local t = terrain.TYPES[cells[i]]
    local name = t and t.name or "unknown"
    census[name] = (census[name] or 0) + 1
  end
  return census
end

-- opts: { seed, flash = "full" | "reduced", fault_no_recovery, reuse }.
-- `reuse` (an earlier presentation state; benchmark restarts only, G4 C6)
-- hands its terrain canvases over to the new state.
function M.new(world, opts)
  opts = opts or {}
  local name = opts.env or "classic"
  local profile, light = env.profile(name)
  local p = {
    env = name,
    lighting = light,
    fx = fx.new(opts.seed or 1, { flash = opts.flash }),
    anim = anim.new(),
    terrain = terrain_view.new(world.cells, {
      profile = profile,
      fault_no_recovery = opts.fault_no_recovery,
      reuse = opts.reuse and opts.reuse.terrain,
    }),
    stats = {},
    terrain_at_load = M.terrain_census(world.cells),
    owner = {}, -- bullet id -> firing tank id, for the tick's attribution
    grenade_left = 0,
    warn = {},
    tick = world.tick,
    skins = M.skins_for(world),
    decor = M.decor_for(world.arena_name),
  }
  local hq = M.hq_decor(world)
  if hq then
    p.decor[#p.decor + 1] = hq
    p.hq = hq
  end
  for _, t in ipairs(world.tanks) do
    p.stats[t.id] = { shots = 0, hits = 0, cells = 0 }
  end
  anim.update(p.anim, world)
  return p
end

-- One presentation tick. `events` and `world` are read only.
function M.motion(p, world, enabled)
  p.motion = enabled and require("src.render.interpolation").new() or nil
  if p.motion then
    require("src.render.interpolation").capture(p.motion, world, {}, cfg.TILE_PX)
  end
end

function M.update(p, events, world)
  if p.motion and world.tick ~= p.tick then
    require("src.render.interpolation").capture(p.motion, world, events, cfg.TILE_PX)
  end
  local stats, owner = p.stats, p.owner
  if p.grenade_left > 0 then
    p.grenade_left = p.grenade_left - 1
  end
  for _, e in ipairs(events) do
    if p.shake_enabled and e.type == "hq_destroyed" then
      p.shake_until = world.tick + 8
    elseif p.shake_enabled and e.type == "tank_destroyed" and not e.archetype then
      p.shake_until = world.tick + 5
    end
    if e.type == "shot" then
      owner[e.bullet] = e.tank
      if stats[e.tank] then
        stats[e.tank].shots = stats[e.tank].shots + 1
      end
    elseif e.type == "tank_hit" and not e.friendly then
      local by = stats[e.by]
      -- an enemy target may have left the list already (G4): its event
      -- names its archetype
      local target = e.archetype and e or fx.tank_by_id(world, e.tank)
      if by and target and target.kind ~= "player" then
        by.hits = by.hits + 1
      end
    elseif e.type == "tank_destroyed" and e.cause == "grenade" then
      p.grenade_left = progress_fx.GRENADE_TICKS
    elseif e.type == "hq_destroyed" and p.hq then
      p.hq.variant = "destroyed"
    elseif e.type == "terrain_destroyed" then
      local by = stats[owner[e.bullet] or 0]
      if by then
        by.cells = by.cells + #e.cells
      end
    end
    terrain_view.on_event(p.terrain, e)
  end
  -- a bullet's events all arrive on its last tick; forget finished bullets
  -- (every terminal bullet event, the HQ hit included: G4 review P2-2)
  for _, e in ipairs(events) do
    if e.type == "bullet_hit_solid" or e.type == "tank_hit" or e.type == "bullet_hit_hq" then
      owner[e.bullet] = nil
    elseif e.type == "bullet_cancel" then
      owner[e.a], owner[e.b] = nil, nil
    end
  end
  fx.update(p.fx, events, world)
  anim.update(p.anim, world)
  p.tick = world.tick
end

return M
