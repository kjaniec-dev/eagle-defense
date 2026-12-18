-- Dynamic lights and emissive (bloom) sources of one frame (G3 R3;
-- G3_PLAN §10.3, clarifications C2, C3, C5; docs/shaders/CONTRACTS.md §6).
-- Pure Lua: no `love`. It reads the presentation state (projectiles, the
-- effect pool, the showcase decor) and never writes it or the world;
-- src/render/post.lua draws the result into the light and emissive
-- canvases.
--
--   * Sources: steady projectile glows; transient muzzle, impact, cancel,
--     explosion (fireball and flash) and respawn impulses keyed by the
--     effect's DRAWN frame (fx.draw_frame), so the flash mode that hides a
--     frame also removes its light; the HQ beacon pulse (config/lighting).
--   * Concealment (C3, T2): every source is classified at its own pixel box
--     each frame (src/render/conceal.lua). hidden -> nothing; partial ->
--     light under the forest stencil ("masked"), no emissive; visible ->
--     light and emissive. A particle emitted by a hidden source
--     (p.concealed) never emits light or bloom.
--   * Flash modes (C5, T1): full -> every source; reduced -> transient
--     impulses at most one step, emissive halved; off -> no transient
--     impulse at all. Steady sources stay (the beacon without its pulse).
--   * G5 sources: the uncollected power-up (above the canopy, so never
--     concealed), power-up carriers (their flash frame) and shielded player
--     tanks; the last two are classified at the tank's own box like every
--     tank, so a carrier or shield under the forest emits no light and no
--     bloom, and a flash mode that hides the flash hides its light.
--   * Pools: CAP_LIGHTS and CAP_EMISSIVE entries allocated once and reused;
--     a source beyond the cap is dropped and counted.
--
-- Coordinates: light texels are 2 x 2 canvas pixels (light canvas 320 x
-- 180), emissive texels 4 x 4 (emissive canvas 160 x 90).

local conceal = require("src.render.conceal")
local fx = require("src.render.fx")
local progress_fx = require("src.render.progress_fx")

local M = {}

M.CAP_LIGHTS = 128
M.CAP_EMISSIVE = 96
M.LIGHT_DIV = 2
M.EMIT_DIV = 4
M.MAX_STEPS = 4

local function slots(n)
  local t = {}
  for i = 1, n do
    t[i] = { x = 0, y = 0, r = 0, s = 0, masked = false, cr = 1, cg = 1, cb = 1, a = 0, kind = "" }
  end
  return t
end

function M.new()
  return {
    lights = slots(M.CAP_LIGHTS),
    n = 0,
    emissive = slots(M.CAP_EMISSIVE),
    ne = 0,
    stats = { dropped = 0, masked = 0, hidden = 0 },
    spec = { 0, 0, 0, 0 }, -- scratch frame entry (no per-frame allocation)
  }
end

local function scale_radius(r, preset)
  return math.max(2, math.floor(r * preset.radius_num / preset.radius_den + 0.5))
end

local function scale_steps(s, preset, transient, flash, fixed)
  s = math.max(1, math.min(M.MAX_STEPS, s + (fixed and 0 or preset.step_bias)))
  if transient and flash == "reduced" then
    s = 1
  end
  return s
end

-- Adds a light centred on canvas pixel (cx, cy) with canvas radius r.
local function add_light(ls, kind, cx, cy, r, s, masked)
  if ls.n >= M.CAP_LIGHTS then
    ls.stats.dropped = ls.stats.dropped + 1
    return
  end
  ls.n = ls.n + 1
  local l = ls.lights[ls.n]
  l.kind = kind
  l.x, l.y = math.floor(cx / M.LIGHT_DIV), math.floor(cy / M.LIGHT_DIV)
  l.r = math.ceil(r / M.LIGHT_DIV)
  l.s = s
  l.masked = masked
  if masked then
    ls.stats.masked = ls.stats.masked + 1
  end
end

-- Adds an emissive (bloom) source centred on canvas pixel (cx, cy).
local function add_emissive(ls, kind, cx, cy, r, color, a)
  if ls.ne >= M.CAP_EMISSIVE then
    ls.stats.dropped = ls.stats.dropped + 1
    return
  end
  ls.ne = ls.ne + 1
  local e = ls.emissive[ls.ne]
  e.kind = kind
  e.x, e.y = math.floor(cx / M.EMIT_DIV), math.floor(cy / M.EMIT_DIV)
  e.r = r
  e.cr, e.cg, e.cb = color[1], color[2], color[3]
  e.a = a
end

-- One source: classification, flash mode, preset; `spec` is a frame entry
-- { radius, steps, emissive radius, emissive alpha }.
local function emit(ls, kind, cls, transient, cx, cy, spec, color, q, fixed)
  if cls == "hidden" then
    ls.stats.hidden = ls.stats.hidden + 1
    return
  end
  if transient and q.flash == "off" then
    return
  end
  local preset = q.preset
  add_light(
    ls,
    kind,
    cx,
    cy,
    scale_radius(spec[1], preset),
    scale_steps(spec[2], preset, transient, q.flash, fixed),
    cls == "partial"
  )
  if q.bloom and cls == "visible" and spec[3] > 0 and spec[4] > 0 then
    local a = spec[4]
    if transient and q.flash == "reduced" then
      a = a * 0.5
    end
    add_emissive(ls, kind, cx, cy, spec[3], color, a)
  end
end

local LIT =
  { muzzle = true, impact = true, cancel = true, fireball = true, flash = true, spawn = true }
M.LIT_SPRITES = LIT

-- Collects this frame's sources. `q`:
--   cells      the world's cells (read only)
--   fx0, fy0   the battlefield origin on the canvas
--   bullets    { { x, y, size, variant } } canvas pixels (the view)
--   fx         the effects state (src/render/fx.lua), read only
--   decor      presentation decor { { sprite, x, y, w, h } } canvas pixels
--   tick       the presentation tick (the beacon pulse)
--   flash      "full" | "reduced" | "off"
--   preset     a config/lighting preset
--   sources    config/lighting sources
--   bloom      true when emissive sources are wanted
--   G5 (all optional): tanks = the view's tanks (x, y, size, kind, carrier,
--   shield; canvas pixels), powerup = { x, y, w, h, frame } (canvas pixels),
--   tick drives the carrier ramp
function M.collect(ls, q)
  ls.n, ls.ne = 0, 0
  ls.stats.dropped, ls.stats.masked, ls.stats.hidden = 0, 0, 0
  local cells, fx0, fy0 = q.cells, q.fx0, q.fy0
  local src = q.sources

  -- projectiles: a steady glow
  local pj = src.projectile
  for _, b in ipairs(q.bullets) do
    local cls = conceal.classify(cells, b.x - fx0, b.y - fy0, b.size, b.size)
    local cx, cy = b.x + math.floor(b.size / 2), b.y + math.floor(b.size / 2)
    local ec = pj.emissive[b.variant] or pj.emissive.player
    local spec = ls.spec
    spec[1], spec[2], spec[3], spec[4] = pj.light.radius, pj.light.steps, pj.emissive.radius, ec[4]
    emit(ls, "projectile", cls, false, cx, cy, spec, ec, q, pj.fixed_steps)
  end

  -- G5: the power-up (above the forest: never concealed), then carriers and
  -- shielded tanks (concealed by their own box)
  local pu = q.powerup
  if pu and src.powerup then
    local def = src.powerup
    local cx, cy = pu.x + math.floor(pu.w / 2), pu.y + math.floor(pu.h / 2)
    emit(ls, "powerup", "visible", def.transient, cx, cy, def.frames[pu.frame], def.color, q)
  end
  for _, t in ipairs(q.tanks or {}) do
    local shield = t.shield and t.shield > 0
    if t.carrier or shield then
      local cls = conceal.classify(cells, t.x - fx0, t.y - fy0, t.size, t.size)
      local cx, cy = t.x + math.floor(t.size / 2), t.y + math.floor(t.size / 2)
      if t.carrier and src.carrier then
        local def = src.carrier
        local frame = progress_fx.carrier_light_frame(progress_fx.carrier_ramp(q.tick, q.flash))
        emit(ls, "carrier", cls, def.transient, cx, cy, def.frames[frame], def.color, q)
      end
      if shield and src.shield then
        local def = src.shield
        emit(ls, "shield", cls, def.transient, cx, cy, def.frames[1], def.color, q)
      end
    end
  end

  -- effects: keyed by the frame actually drawn under the flash mode
  local st = q.fx
  if st then
    for _, p in ipairs(st.pool) do
      if p.on and LIT[p.sprite] and not p.concealed then
        local f = fx.draw_frame(st, p)
        local def = src[p.sprite]
        if f and def then
          local x, y = fx.position(p)
          local spec = def.frames[math.min(f, #def.frames)]
          local cls = conceal.classify(cells, x, y, p.w, p.h)
          local cx, cy = fx0 + x + math.floor(p.w / 2), fy0 + y + math.floor(p.h / 2)
          emit(ls, p.sprite, cls, def.transient, cx, cy, spec, def.color, q)
        end
      end
    end
  end

  -- A visible terrain-mounted source may cast its pool over canopy.
  local fixture = q.fixture
  if fixture then
    local kind = q.fixture_kind or "lamp"
    local steps = fixture.steps
    if fixture.period and q.flash == "full" and q.tick % fixture.period < fixture.period / 2 then
      steps = steps + 1
    end
    for _, site in ipairs(q.fixtures) do
      local cx, cy = fx0 + site.x + 3, fy0 + site.y + 2
      add_light(ls, kind, cx, cy, fixture.radius, steps, false)
      if q.bloom then
        local core, halo = fixture.core, fixture.halo
        add_emissive(ls, kind, cx, cy, halo[5], halo, halo[4])
        add_emissive(ls, kind, cx, cy, core[5], core, core[4])
      end
    end
  end

  -- the HQ beacon (the showcase decor, a stage's HQ); it goes out when the
  -- HQ is destroyed (G4_PLAN §8)
  local bc = src.beacon
  for _, dc in ipairs(q.decor or {}) do
    if dc.sprite == "hq" and dc.variant ~= "destroyed" then
      local pulse = q.flash == "full" and (q.tick % bc.period) < bc.period / 2
      local spec = pulse and bc.high or bc.low
      local cls = conceal.classify(cells, dc.x - fx0, dc.y - fy0, dc.w, dc.h)
      local cx, cy = dc.x + math.floor(dc.w / 2), dc.y + math.floor(dc.h / 2)
      emit(ls, "beacon", cls, false, cx, cy, spec, bc.color, q)
    end
  end
  return ls
end

-- Every light stamp (r, s) and emissive radius any source can ask for
-- under any preset and flash mode, so the post stack builds them all up
-- front and texture memory never changes during play (C7).
function M.stamp_set(lighting)
  local lights, emissive, seen = {}, {}, {}
  local function add(spec, preset, fixed)
    local r = math.ceil(scale_radius(spec[1], preset) / M.LIGHT_DIV)
    for _, flash in ipairs({ "full", "reduced" }) do
      for _, transient in ipairs({ true, false }) do
        local s = scale_steps(spec[2], preset, transient, flash, fixed)
        local key = r * 8 + s
        if not seen[key] then
          seen[key] = true
          lights[#lights + 1] = { r, s }
        end
      end
    end
    if spec[3] and spec[3] > 0 then
      emissive[spec[3]] = true
    end
  end
  for _, name in ipairs(lighting.order) do
    local preset = lighting.presets[name]
    for kind, src in pairs(lighting.sources) do
      if kind == "projectile" then
        add({ src.light.radius, src.light.steps, src.emissive.radius }, preset, src.fixed_steps)
      elseif kind == "beacon" then
        add(src.low, preset)
        add(src.high, preset)
      else
        for _, spec in ipairs(src.frames) do
          add(spec, preset)
        end
      end
    end
  end
  for _, environment in pairs(lighting.environments) do
    local fixture = environment.fixture
    if fixture then
      local unscaled = { radius_num = 1, radius_den = 1 }
      add({ fixture.radius, fixture.steps, fixture.core[5] }, unscaled, true)
      if fixture.period then
        add({ fixture.radius, fixture.steps + 1 }, unscaled, true)
      end
      emissive[fixture.halo[5]] = true
    end
  end
  local radii = {}
  for r in pairs(emissive) do
    radii[#radii + 1] = r
  end
  table.sort(radii)
  table.sort(lights, function(a, b)
    return a[1] * 8 + a[2] < b[1] * 8 + b[2]
  end)
  return lights, radii
end

-- 2 x 2 ordered dither thresholds.
local BAYER = { [0] = { [0] = 0.0, 0.5 }, { [0] = 0.75, 0.25 } }

-- A light stamp: (2r + 1)^2 light texels; px[i] = level 0..s (steps added
-- at that texel). Concentric rings from s at the centre to 0 at radius r,
-- with dithered ring edges.
function M.light_stamp(r, s)
  local n = 2 * r + 1
  local px = {}
  for y = 0, n - 1 do
    for x = 0, n - 1 do
      local dx, dy = x - r, y - r
      local d = math.sqrt(dx * dx + dy * dy)
      local v = s * (1 - d / (r + 0.5)) + BAYER[y % 2][x % 2]
      px[y * n + x + 1] = math.max(0, math.min(s, math.floor(v)))
    end
  end
  return { w = n, h = n, px = px }
end

-- An emissive stamp: (2r + 1)^2 texels of intensity 0..1 (a soft core).
function M.emissive_stamp(r)
  local n = 2 * r + 1
  local px = {}
  for y = 0, n - 1 do
    for x = 0, n - 1 do
      local dx, dy = x - r, y - r
      local t = math.max(0, 1 - math.sqrt(dx * dx + dy * dy) / (r + 1))
      px[y * n + x + 1] = t * t
    end
  end
  return { w = n, h = n, px = px }
end

return M
