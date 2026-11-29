-- Presentation effects (G3_PLAN §5, §7.1, §7.3; clarifications C2, C3, C5).
-- Pure Lua: no `love`. It consumes the sim events drained each tick and
-- reads the world; it never writes either (tests/app/presentation_purity_spec
-- replays all eight goldens with it attached).
--
--   * Clock: the sim tick only. `update` runs once per simulated tick from
--     the arena state; `draw` code reads the state and never advances it.
--   * Pool: CAP particle slots, allocated once in `new` and reused; a spawn
--     takes a free slot or is dropped (counted in stats.dropped). Caps: the
--     whole pool (CAP), each explosion (EXPLOSION_CAP), each destruction
--     event (DEBRIS_CAP) and the decal ring (DECAL_CAP).
--   * RNG: a presentation instance of src/core/rng, seeded per arena load;
--     the sim RNG is never touched.
--   * Concealment (C3): every particle is re-classified each tick at its own
--     pixel box; anything not fully outside the forest is drawn below the
--     canopy ("below"), so no effect ever draws over a canopy pixel.
--   * Flash control (C5): opts.flash = "reduced" drops the full-bright
--     frames (the explosion flash, the cancel burst's white frame, the
--     first muzzle frame) and uses the dimmer dummy hit flash.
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
  }
end

-- A new effects state for one arena load.
function M.new(seed, opts)
  opts = opts or {}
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
    blocked = {}, -- tank id -> true while its respawn is blocked
    rng = rng_mod.new(seed or 1),
    tick = 0,
    flash = opts.flash or "full",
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

-- Effects of one sim event. `world` is read only.
local function on_event(st, e, world)
  local t = e.type
  if t == "shot" then
    local b = DIR_BACK[e.dir] or { 0, 0 }
    local cx, cy = px(e.x) + b[1] * 2, px(e.y) + b[2] * 2
    local p = anim(st, "muzzle", e.dir, 3, 2, 9, 9, cx, cy)
    if p and st.flash == "reduced" then
      p.age = 2 -- skip the full-bright first frame
    end
  elseif t == "bullet_cancel" then
    local cx, cy = px(e.x), px(e.y)
    local p = anim(st, "cancel", "classic", 5, 2, 11, 11, cx, cy)
    if p and st.flash == "reduced" then
      p.age = 2
    end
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
      if n < M.DEBRIS_CAP then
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
      end
      if steel then
        sparks(st, c * 6 + 3, r * 6 + 3, 2, { 10, 24 }, { 5, 10 }, SPARK_COOL)
      end
    end
  elseif t == "tank_hit" then
    local target = world.tanks[e.tank]
    if not target then
      return
    end
    if e.friendly then
      sparks(st, px(e.x), px(e.y), 3, { 8, 16 }, { 4, 7 }, SPARK_HOT)
    elseif target.kind == "player" then
      -- multi-stage explosion at the tank's box (the tank has left the
      -- field this tick and respawns on the next one, G1-D2)
      local cx, cy = px(target.x) + 12, px(target.y) + 12
      local before = st.stats.spawned
      if st.flash ~= "reduced" then
        anim(st, "flash", "classic", 2, 2, 32, 32, cx, cy)
      end
      anim(st, "fireball", "classic", 8, 3, 32, 32, cx, cy, st.flash ~= "reduced" and 2 or 0)
      for k = 1, 7 do
        local p = anim(
          st,
          "smoke",
          "v" .. (k % 2),
          6,
          5,
          12,
          12,
          cx + rnd(st, -7, 7),
          cy + rnd(st, -7, 7),
          8 + k * 3
        )
        if p then
          p.vx, p.vy, p.drag = rnd(st, -3, 3), -rnd(st, 2, 5), 0
        end
      end
      for _ = 1, 8 do
        if st.stats.spawned - before < M.EXPLOSION_CAP then
          local ang = rnd(st, 0, 359) * math.pi / 180
          local sp = rnd(st, 10, 26)
          mover(
            st,
            "chunk",
            "metal",
            rnd(st, 1, 6),
            cx,
            cy,
            math.floor(math.cos(ang) * sp + 0.5),
            math.floor(math.sin(ang) * sp + 0.5),
            rnd(st, 30, 46),
            nil,
            rnd(st, 14, 28)
          )
        end
      end
      local left = M.EXPLOSION_CAP - (st.stats.spawned - before)
      sparks(st, cx, cy, math.min(14, math.max(0, left)), { 16, 40 }, { 8, 18 }, EMBER)
      decal(st, "scorch", (cx + cy) % 2, cx - 12, cy - 12, M.SCORCH_TICKS)
    else
      -- dummies are never destroyed: a hit flash and impact sparks
      st.hitflash[e.tank] = M.HIT_FLASH_TICKS
      sparks(st, px(e.x), px(e.y), 6, { 10, 24 }, { 5, 10 }, SPARK_HOT)
    end
  elseif t == "tank_respawn" then
    st.blocked[e.tank] = nil
    anim(st, "spawn", "classic", 8, 3, 32, 32, px(e.x) + 12, px(e.y) + 12)
  elseif t == "respawn_blocked" then
    st.blocked[e.tank] = true
  end
end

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
      p.layer = conceal.classify(cells, x, y, p.w, p.h) == "visible" and "above" or "below"
    end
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

return M
