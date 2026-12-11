-- Presentation effects (G3_PLAN §5, §7.1, §7.3; clarifications C2, C3, C5;
-- R2 fix pass §18.13). Pure Lua: no `love`. It consumes the sim events
-- drained each tick and reads the world; it never writes either
-- (tests/app/presentation_purity_spec replays all eight goldens with it
-- attached).
--
--   * Clock: the sim tick only. `update` runs once per simulated tick from
--     the arena state; `draw` code reads the state and never advances it.
--   * Pool: CAP particle slots, allocated once in `new` and reused; a spawn
--     takes a free slot or is dropped (counted in stats.dropped). Caps: the
--     whole pool (CAP), each explosion (EXPLOSION_CAP), each destruction
--     event (DEBRIS_CAP) and the decal ring (DECAL_CAP). Spawns never depend
--     on the flash mode, so the caps hold in every mode.
--   * RNG: a presentation instance of src/core/rng, seeded per arena load;
--     the sim RNG is never touched.
--   * Concealment (C3, T2): every particle is re-classified each tick at its
--     own pixel box; anything not fully outside the forest is drawn below
--     the canopy ("below"). A particle whose SOURCE was fully hidden in the
--     forest when it was emitted (a hidden tank's muzzle flash or
--     explosion, a hidden bullet's impact or cancel, a respawn under the
--     canopy) is drawn only while its own box is fully hidden, never where
--     it could show past the canopy ("none"), so no trail, flash or
--     escaping particle reveals a hidden source. Blocked-respawn markers are
--     classified the same way by their spawn box.
--   * Flash control (C5, T1): st.flash is "full", "reduced" or "off" and is
--     applied when a frame is chosen for drawing (`draw_frame`,
--     `hitflash_frame`, `marker_frame`), so a mode change also applies to
--     effects already running. Reduced drops every full-bright frame
--     (FLASH_MAP); off also drops the muzzle flash, the cancel burst and the
--     dummy hit flash and stops the marker pulse, while the essential
--     feedback (projectiles, impacts, sparks, debris, the fireball, smoke,
--     scorch and the respawn) stays.
--
-- Positions are field pixels (origin at the battlefield's top-left), kept
-- in 1/16 px fixed point for motion; draws use the integer pixel.

local rng_mod = require("src.core.rng")
local layout = require("src.render.layout")
local conceal = require("src.render.conceal")

local M = {}

M.CAP = 320
M.EXPLOSION_CAP = 40
M.DEBRIS_CAP = 12
M.DECAL_CAP = 160
M.SUB = 16
M.TILE_PX = 24

-- The explosion sprites are 40 x 40: the approved peak visible fireball
-- (owner, 2026-11-29, G3_PLAN §18.13); presentation only.
M.BLAST_PX = 40
M.FIREBALL_FRAMES = 10
M.FIREBALL_TPF = 3
M.PUFF_FRAMES = 7

M.FLASH_MODES = { "full", "reduced", "off" }

-- Frame substitutions per flash mode: map[sprite][frame] = the frame drawn
-- instead, or false to draw nothing. Frames not listed draw unchanged.
-- Every frame with a full-bright area (tests/render/flash_spec.lua derives
-- them from the built atlas) is mapped away in "reduced" and "off".
M.FLASH_MAP = {
  full = {},
  reduced = {
    flash = { false, false },
    muzzle = { 2 },
    cancel = { 2 },
    impact = { 2 },
    fireball = { 3, 3 },
    spawn = { [7] = 6 },
  },
  off = {
    flash = { false, false },
    muzzle = { false, false },
    cancel = { false, false },
    impact = { 2 },
    fireball = { 3, 3 },
    spawn = { [7] = 6 },
  },
}

-- Lifetimes in ticks.
M.HIT_FLASH_TICKS = 8
M.RUBBLE_TICKS = 1200 -- 20 s, the last third fading through dither stages
M.SCORCH_TICKS = 1500

local SUB = M.SUB

local function px(u)
  return layout.px(u, M.TILE_PX)
end

local function new_particle()
  return {
    on = false,
    sprite = "",
    variant = "",
    frame = 1,
    frames = 1,
    tpf = 1,
    x = 0,
    y = 0,
    vx = 0,
    vy = 0,
    z = 0,
    vz = 0,
    gz = 0,
    drag = 0,
    w = 1,
    h = 1,
    age = 0,
    life = 1,
    delay = 0,
    colors = nil,
    layer = "below",
    concealed = false, -- emitted by a source fully hidden in the forest
  }
end

-- A new effects state for one arena load.
function M.new(seed, opts)
  opts = opts or {}
  assert(not opts.flash or M.FLASH_MAP[opts.flash], "fx: unknown flash mode")
  local pool = {}
  for i = 1, M.CAP do
    pool[i] = new_particle()
  end
  local decals = {}
  for i = 1, M.DECAL_CAP do
    decals[i] = { on = false, sprite = "", frame = 1, x = 0, y = 0, age = 0, life = 1, variant = 0 }
  end
  return {
    pool = pool,
    cursor = 1,
    decals = decals,
    decal_next = 1,
    hitflash = {}, -- tank id -> ticks left
    blocked = {}, -- tank id -> marker layer ("above", "below", "none") while blocked
    -- the pending enemy spawn marker (stages): field pixels and layer
    enemy_marker = { on = false, x = 0, y = 0, layer = "none" },
    rng = rng_mod.new(seed or 1),
    tick = 0,
    flash = opts.flash or "full",
    emitter_hidden = false, -- concealment of the event being consumed (T2)
    stats = { spawned = 0, dropped = 0, active = 0, peak = 0 },
  }
end

-- Takes a free slot (or nil when the pool is full; the spawn is dropped).
local function take(st)
  local pool, n = st.pool, M.CAP
  for k = 0, n - 1 do
    local i = (st.cursor + k - 1) % n + 1
    local p = pool[i]
    if not p.on then
      st.cursor = i % n + 1
      p.on = true
      p.age, p.delay, p.z, p.vz, p.gz, p.vx, p.vy, p.drag = 0, 0, 0, 0, 0, 0, 0, 0
      p.colors = nil
      p.frame, p.frames, p.tpf = 1, 1, 1
      p.concealed = st.emitter_hidden
      st.stats.spawned = st.stats.spawned + 1
      return p
    end
  end
  st.stats.dropped = st.stats.dropped + 1
  return nil
end

-- An animated sprite effect centred on field pixel (cx, cy).
local function anim(st, sprite, variant, frames, tpf, w, h, cx, cy, delay)
  local p = take(st)
  if not p then
    return nil
  end
  p.sprite, p.variant, p.frames, p.tpf = sprite, variant, frames, tpf
  p.w, p.h = w, h
  p.x, p.y = (cx - math.floor(w / 2)) * SUB, (cy - math.floor(h / 2)) * SUB
  p.life = frames * tpf
  p.delay = delay or 0
  return p
end

-- Random integer in [lo, hi] from the presentation RNG.
local function rnd(st, lo, hi)
  return lo + st.rng:next_u32() % (hi - lo + 1)
end

-- A moving particle (spark dot or debris chunk). Velocities in 1/16 px per
-- tick; `hop` gives it a height arc (debris bouncing on the ground).
local function mover(st, sprite, variant, frame, cx, cy, vx, vy, life, colors, hop)
  local p = take(st)
  if not p then
    return nil
  end
  p.sprite, p.variant, p.frame, p.frames, p.tpf = sprite, variant, frame, 1, life
  p.w, p.h = sprite == "chunk" and 3 or 1, sprite == "chunk" and 3 or 1
  p.x, p.y = cx * SUB, cy * SUB
  p.vx, p.vy = vx, vy
  p.life = life
  p.colors = colors
  p.drag = 1
  if hop then
    p.vz, p.gz = hop, 3
  end
  return p
end

local SPARK_HOT = { "white", "gold5", "gold4", "orange", "red" }
local SPARK_COOL = { "white", "foam", "water5", "steel4" }
local EMBER = { "gold5", "orange", "red", "crimson" }

-- Radial burst of `n` spark dots.
local function sparks(st, cx, cy, n, speed, life, colors)
  for _ = 1, n do
    local ang = rnd(st, 0, 359) * math.pi / 180
    local sp = rnd(st, speed[1], speed[2])
    mover(
      st,
      "dot",
      colors[1],
      1,
      cx,
      cy,
      math.floor(math.cos(ang) * sp + 0.5),
      math.floor(math.sin(ang) * sp + 0.5),
      rnd(st, life[1], life[2]),
      colors
    )
  end
end

local function decal(st, sprite, variant, x, y, life)
  local d = st.decals[st.decal_next]
  st.decal_next = st.decal_next % M.DECAL_CAP + 1
  d.on, d.sprite, d.variant, d.x, d.y, d.age, d.life = true, sprite, variant, x, y, 0, life
end

local DIR_BACK = { up = { 0, 1 }, down = { 0, -1 }, left = { 1, 0 }, right = { -1, 0 } }

-- Field-pixel box of a tank (its sim box).
local function tank_box(t)
  local s = px(t.size or 256)
  return px(t.x), px(t.y), s, s
end

-- Field-pixel box of a bullet centred on the sim point (ux, uy).
local function bullet_box(world, ux, uy)
  local s = math.max(1, px(world.tuning and world.tuning.bullet_size or 24))
  return px(ux) - math.floor(s / 2), px(uy) - math.floor(s / 2), s, s
end

-- True when the source box is fully under the forest canopy (C3).
local function hidden(world, x, y, w, h)
  return conceal.classify(world.cells, x, y, w, h) == "hidden"
end

-- The tank with id `id`, or nil (G4 C4: ids are not array indexes, and a
-- destroyed enemy has already left the list when its events are read). The
-- entry at index `id` is taken when it carries that id (arena worlds, where
-- ids equal indexes, and the read-only proxies of the perf stress and the
-- occlusion test, which add a stand-in tank at a free index); otherwise
-- the list is searched.
local function tank_by_id(world, id)
  local t = world.tanks[id]
  if t and t.id == id then
    return t
  end
  for _, o in ipairs(world.tanks) do
    if o.id == id then
      return o
    end
  end
  return nil
end
M.tank_by_id = tank_by_id

-- True when a tank-sized box at sim point (ux, uy) is fully hidden.
local function box_hidden(world, ux, uy)
  local s = px(256)
  return hidden(world, px(ux), px(uy), s, s)
end

-- The concealment of an event's source (T2): the shooter's box when it
-- fired for a muzzle flash, the bullet for impacts, cancels and hits, the target tank for an
-- explosion (a destroyed enemy's box from its event), the spawn box for a
-- respawn or an enemy spawn, the HQ box for its explosion. Terrain
-- destruction never comes from a hidden source (forest is not
-- destructible, the cells are visible).
local function source_hidden(e, world)
  local t = e.type
  if t == "shot" then
    if e.tank_x then
      -- the shooter's box when it fired, from the event: correct even when
      -- the shooter was destroyed (or respawned) in the same tick (G4
      -- review P2-2)
      return box_hidden(world, e.tank_x, e.tank_y)
    end
    -- presentation-only shot events without the shooter box (review
    -- sheets, perf stress proxies)
    local shooter = tank_by_id(world, e.tank)
    if shooter then
      return hidden(world, tank_box(shooter))
    end
    return hidden(world, bullet_box(world, e.x, e.y))
  elseif t == "bullet_cancel" or t == "bullet_hit_solid" then
    return hidden(world, bullet_box(world, e.x, e.y))
  elseif t == "tank_hit" then
    local target = tank_by_id(world, e.tank)
    if target and target.kind == "player" and not e.friendly then
      return hidden(world, tank_box(target))
    end
    return hidden(world, bullet_box(world, e.x, e.y))
  elseif t == "tank_respawn" or t == "tank_spawn" or t == "tank_destroyed" then
    return box_hidden(world, e.x, e.y)
  elseif t == "hq_destroyed" then
    return box_hidden(world, e.x, e.y)
  end
  return false
end
M.source_hidden = source_hidden

-- The tank explosion at a tank box (R2-03): a full-bright flash (drawn
-- only with flash "full"), the 40 px fireball (one of two asymmetric
-- variants), a dust shock ring, smoke puffs that take over as the fireball
-- cools, metal debris thrown away from the hit (biased along the shell's
-- travel), and embers filling the explosion up to its cap. (hit_ux,
-- hit_uy) is the hit point and (box_ux, box_uy) the box's top-left, in sim
-- units, both from the event or the target, so it plays the same for a
-- player that respawns and an enemy that has left the tank list (G4 C5).
local function explosion(st, hit_ux, hit_uy, box_ux, box_uy)
  local cx, cy = px(box_ux) + 12, px(box_uy) + 12
  local B = M.BLAST_PX
  local before = st.stats.spawned
  local fb = rnd(st, 0, 1) == 0 and "a" or "b"
  anim(st, "fireball", fb, M.FIREBALL_FRAMES, M.FIREBALL_TPF, B, B, cx, cy)
  anim(st, "flash", "classic", 2, 2, B, B, cx, cy)
  anim(st, "shock", "classic", 5, 2, B, B, cx, cy, 1)
  -- push: from the hit point through the tank's centre (the shell's travel)
  local hx, hy = px(hit_ux), px(hit_uy)
  local pushx = hx < cx - 3 and 1 or (hx > cx + 3 and -1 or 0)
  local pushy = hy < cy - 3 and 1 or (hy > cy + 3 and -1 or 0)
  -- smoke puffs rise from the rim as the fireball cools (its frames 6-9)
  for k = 1, 7 do
    local p = anim(
      st,
      "smoke",
      "v" .. (k % 2),
      M.PUFF_FRAMES,
      5,
      16,
      16,
      cx + rnd(st, -10, 10) + pushx * 3,
      cy + rnd(st, -10, 10) + pushy * 3,
      15 + k * 2
    )
    if p then
      p.vx, p.vy, p.drag = rnd(st, -4, 4) + pushx * 2, -rnd(st, 2, 6) + pushy * 2, 0
    end
  end
  for k = 1, 10 do
    if st.stats.spawned - before < M.EXPLOSION_CAP then
      local ang = rnd(st, 0, 359) * math.pi / 180
      local big = k <= 3
      local sp = big and rnd(st, 18, 32) or rnd(st, 10, 28)
      mover(
        st,
        "chunk",
        "metal",
        rnd(st, 1, 6),
        cx + rnd(st, -3, 3),
        cy + rnd(st, -3, 3),
        math.floor(math.cos(ang) * sp + 0.5) + pushx * 10,
        math.floor(math.sin(ang) * sp + 0.5) + pushy * 10,
        rnd(st, 34, 52),
        nil,
        big and rnd(st, 26, 36) or rnd(st, 14, 26)
      )
    end
  end
  local left = M.EXPLOSION_CAP - (st.stats.spawned - before)
  -- embers fill the explosion up to its cap (24 asked, trimmed to the cap)
  sparks(st, cx, cy, math.min(24, math.max(0, left)), { 16, 44 }, { 10, 22 }, EMBER)
  decal(st, "scorch", (cx + cy) % 2, cx - 12, cy - 12, M.SCORCH_TICKS)
end

-- Effects of one sim event. `world` is read only.
local function on_event(st, e, world)
  local t = e.type
  st.emitter_hidden = source_hidden(e, world)
  if t == "shot" then
    local b = DIR_BACK[e.dir] or { 0, 0 }
    local cx, cy = px(e.x) + b[1] * 2, px(e.y) + b[2] * 2
    anim(st, "muzzle", e.dir, 3, 2, 9, 9, cx, cy)
  elseif t == "bullet_cancel" then
    local cx, cy = px(e.x), px(e.y)
    anim(st, "cancel", "classic", 5, 2, 11, 11, cx, cy)
    sparks(st, cx, cy, 6, { 10, 22 }, { 6, 12 }, SPARK_HOT)
  elseif t == "bullet_hit_solid" then
    local cx, cy = px(e.x), px(e.y)
    if e.kind == "bound" then
      anim(st, "impact", "bound", 4, 2, 7, 7, cx, cy)
      sparks(st, cx, cy, 3, { 8, 16 }, { 4, 8 }, SPARK_HOT)
    elseif e.terrain == "brick" then
      anim(st, "impact", "brick", 4, 2, 7, 7, cx, cy)
    else
      anim(st, "impact", "steel", 4, 2, 7, 7, cx, cy)
      sparks(st, cx, cy, 6, { 14, 30 }, { 5, 10 }, SPARK_COOL)
    end
  elseif t == "terrain_destroyed" then
    local steel = e.terrain == "steel"
    local n = 0
    for _, i in ipairs(e.cells) do
      local c, r = (i - 1) % 52, math.floor((i - 1) / 52)
      decal(st, "rubble", steel and 1 or (c * 7 + r * 3) % 4, c * 6, r * 6, M.RUBBLE_TICKS)
      local count = steel and 1 or 2
      for _ = 1, count do
        if n < M.DEBRIS_CAP then
          n = n + 1
          local ang = rnd(st, 0, 359) * math.pi / 180
          local sp = rnd(st, 6, 18)
          mover(
            st,
            "chunk",
            steel and "metal" or "brick",
            rnd(st, 1, 6),
            c * 6 + rnd(st, 1, 4),
            r * 6 + rnd(st, 1, 4),
            math.floor(math.cos(ang) * sp + 0.5),
            math.floor(math.sin(ang) * sp + 0.5),
            rnd(st, 26, 40),
            nil,
            rnd(st, 10, 22)
          )
        end
      end
      if steel then
        sparks(st, c * 6 + 3, r * 6 + 3, 2, { 10, 24 }, { 5, 10 }, SPARK_COOL)
      end
    end
  elseif t == "tank_hit" then
    local target = tank_by_id(world, e.tank)
    if e.archetype then
      -- a G4 enemy (it may have left the list already): sparks always, the
      -- hit flash while it survives; tank_destroyed plays the explosion
      if not e.friendly and e.hp_left > 0 then
        st.hitflash[e.tank] = M.HIT_FLASH_TICKS
      end
      local n = e.friendly and 3 or 6
      sparks(st, px(e.x), px(e.y), n, { 10, 24 }, { 5, 10 }, SPARK_HOT)
      return
    end
    if not target then
      return
    end
    if e.friendly then
      sparks(st, px(e.x), px(e.y), 3, { 8, 16 }, { 4, 7 }, SPARK_HOT)
    elseif target.kind == "player" then
      explosion(st, e.x, e.y, target.x, target.y)
    else
      -- dummies are never destroyed: a hit flash and impact sparks
      st.hitflash[e.tank] = M.HIT_FLASH_TICKS
      sparks(st, px(e.x), px(e.y), 6, { 10, 24 }, { 5, 10 }, SPARK_HOT)
    end
  elseif t == "tank_destroyed" then
    st.hitflash[e.tank] = nil
    -- a Grenade kill (G5) has no bullet and so no hit point: the explosion
    -- is centred on the tank (no push)
    explosion(st, e.hit_x or e.x + 128, e.hit_y or e.y + 128, e.x, e.y)
  elseif t == "hq_destroyed" then
    -- the HQ box: no hit point in the event, so no push
    explosion(st, e.x + 128, e.y + 128, e.x, e.y)
  elseif t == "tank_spawn" then
    anim(st, "spawn", "classic", 8, 3, 32, 32, px(e.x) + 12, px(e.y) + 12)
  elseif t == "tank_respawn" then
    st.blocked[e.tank] = nil
    anim(st, "spawn", "classic", 8, 3, 32, 32, px(e.x) + 12, px(e.y) + 12)
  elseif t == "respawn_blocked" then
    st.blocked[e.tank] = "none" -- classified at the end of the tick
  end
  st.emitter_hidden = false
end

-- Layer of a particle at field pixel box (x, y, w, h) this tick (C3, T2).
local function layer_of(cells, p, x, y)
  local cls = conceal.classify(cells, x, y, p.w, p.h)
  if p.concealed then
    return cls == "hidden" and "below" or "none"
  end
  return cls == "visible" and "above" or "below"
end
M.layer_of = layer_of

-- One presentation tick: ages and moves the particles, consumes the tick's
-- events, re-classifies concealment. `world` and `events` are read only.
function M.update(st, events, world)
  st.tick = st.tick + 1
  local cells = world.cells
  local active = 0
  for _, p in ipairs(st.pool) do
    if p.on then
      if p.delay > 0 then
        p.delay = p.delay - 1
      else
        p.age = p.age + 1
        if p.age >= p.life then
          p.on = false
        else
          p.x, p.y = p.x + p.vx, p.y + p.vy
          if p.drag > 0 and p.age % 4 == 0 then
            p.vx = p.vx - math.floor(p.vx / 4)
            p.vy = p.vy - math.floor(p.vy / 4)
          end
          if p.gz > 0 then
            p.z = p.z + p.vz
            p.vz = p.vz - p.gz
            if p.z <= 0 then
              p.z = 0
              p.vz = -math.floor(p.vz / 3) -- a small bounce
              p.vx, p.vy = math.floor(p.vx / 2), math.floor(p.vy / 2)
              if p.vz < 4 then
                p.vz, p.gz = 0, 0
              end
            end
          end
          if p.colors then
            local k = math.floor(p.age * #p.colors / p.life) + 1
            p.variant = p.colors[math.min(k, #p.colors)]
          else
            p.frame = math.min(p.frames, math.floor(p.age / p.tpf) + 1)
          end
        end
      end
    end
  end
  for _, d in ipairs(st.decals) do
    if d.on then
      d.age = d.age + 1
      if d.age >= d.life then
        d.on = false
      end
    end
  end
  for id, left in pairs(st.hitflash) do
    st.hitflash[id] = left > 1 and left - 1 or nil
  end
  for _, e in ipairs(events) do
    on_event(st, e, world)
  end
  for _, p in ipairs(st.pool) do
    if p.on then
      active = active + 1
      local x, y = math.floor(p.x / SUB), math.floor(p.y / SUB) - math.floor(p.z / SUB)
      p.layer = layer_of(cells, p, x, y)
    end
  end
  -- blocked-respawn markers (28 x 28 around the 24 px spawn box): hidden
  -- spawn -> not drawn; partly under the canopy -> below it; else above
  local s = px(256)
  for _, t in ipairs(world.tanks) do
    if st.blocked[t.id] then
      local cls = conceal.classify(cells, px(t.spawn_x), px(t.spawn_y), s, s)
      st.blocked[t.id] = cls == "hidden" and "none" or (cls == "visible" and "above" or "below")
    end
  end
  -- the pending enemy spawn marker of a stage (G4 C4: at most one), read
  -- from the world each tick and classified like a blocked respawn
  local m = world.spawner and world.spawner.marker
  if m then
    local cls = conceal.classify(cells, px(m.x), px(m.y), s, s)
    local em = st.enemy_marker
    em.on, em.x, em.y = true, px(m.x), px(m.y)
    em.layer = cls == "hidden" and "none" or (cls == "visible" and "above" or "below")
  else
    st.enemy_marker.on = false
  end
  st.stats.active = active
  if active > st.stats.peak then
    st.stats.peak = active
  end
end

-- Draw position of a particle (integer field pixels), or nil while delayed.
function M.position(p)
  if p.delay > 0 then
    return nil
  end
  return math.floor(p.x / SUB), math.floor(p.y / SUB) - math.floor(p.z / SUB)
end

-- Frame (1-based) of a decal: fresh, then fading stages over the last third.
function M.decal_frame(d, stages)
  local fade_from = math.floor(d.life * 2 / 3)
  local stage = 0
  if d.age >= fade_from then
    stage = math.min(
      stages - 1,
      1 + math.floor((d.age - fade_from) * (stages - 1) / (d.life - fade_from))
    )
  end
  return d.variant * stages + stage + 1
end

-- True while dummy `id` shows its hit flash on this tick (2 on, 2 off, twice).
function M.flashing(st, id)
  local left = st.hitflash[id]
  return left ~= nil and math.floor((M.HIT_FLASH_TICKS - left) / 2) % 2 == 0
end

-- The frame to draw for particle `p` under the current flash mode, or nil
-- when it is not drawn (delayed, or mapped away by FLASH_MAP).
function M.draw_frame(st, p)
  if p.delay > 0 then
    return nil
  end
  local map = (M.FLASH_MAP[st.flash] or M.FLASH_MAP.full)[p.sprite]
  if map then
    local r = map[p.frame]
    if r == false then
      return nil
    elseif r then
      return r
    end
  end
  return p.frame
end

-- Hit-flash frame of dummy `id` this tick: 1 full, 2 dim (reduced), nil
-- when none is drawn. Off draws no hit flash at all (the impact sparks and
-- the HUD counter stay as the hit feedback).
function M.hitflash_frame(st, id)
  if st.flash == "off" or not M.flashing(st, id) then
    return nil
  end
  return st.flash == "reduced" and 2 or 1
end

-- Frame of a blocked-respawn marker at presentation tick `tick`: it pulses
-- (1/2 every 8 ticks), and holds steady with flash control off.
function M.marker_frame(st, tick)
  if st.flash == "off" then
    return 1
  end
  return math.floor(tick / 8) % 2 + 1
end

-- Draw pass of a particle within its layer: ground-level debris and the
-- dust ring first (1, so they pass under the fireball), then the rest (2),
-- then flash-class sprites (3, the explosion flash over its fireball).
local PASS = { chunk = 1, shock = 1, flash = 3 }
M.PASSES = 3
function M.draw_pass(p)
  return PASS[p.sprite] or 2
end

-- Sets the flash mode (F10 and tests); applies to running effects too.
function M.set_flash(st, mode)
  assert(M.FLASH_MAP[mode], "fx: unknown flash mode " .. tostring(mode))
  st.flash = mode
end

return M
