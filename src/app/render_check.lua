-- Real-app render check (G3_PLAN §6 "Proof", §13.3; clarifications C2, C4).
-- `love . --render-check=tests/fixtures/replays/<name>.lua` replays a
-- golden's InputFrames in the real app (one tick per frame) and, at every
-- checkpoint of the golden and on the last tick:
--   1. sim: the world hash equals the golden's checkpoint (the replay
--      really ran as recorded);
--   2. cells: it renders the classification frame (terrain cache, the
--      animated layer at this tick, the canopy; no entities, decals,
--      shadows or particles) into its own 312 x 312 canvas, reads it back
--      and classifies every 6 x 6 cell by palette signature
--      (src/render/terrain_class.lua); the result must equal w.cells
--      exactly;
--   3. palette: every pixel of the world canvas is a master-palette colour
--      with alpha 255 (the shader-off frame is palette-pure, C2);
--   4. placement: the terrain cache appears unscaled at (164, 24) in the
--      world canvas: every pixel of every cell that nothing covers
--      (no water, ice glint or forest cell; no tank, shadow, bullet,
--      particle or decal nearby) equals the cache pixel.
-- After the replay it switches arenas with F6 through every arena and
-- back, and repeats checks 2-4 after each switch (C4). It prints one
-- RENDER-CHECK line and sets the exit code (0 = OK).
--
-- Campaign stages (G4 review P2-3): a stage golden opens its stage with
-- its player count (`--render-check-ticks=N` bounds the replay to its
-- first N ticks). On the first tick the app's selection must be the
-- golden's identity (stage, players, stage_id, tuning_id; for an arena its
-- name and arena_id). At every check, each enemy on the field whose box is
-- not under the canopy must be drawn (at least ENEMY_MIN_PIXELS of its box
-- differ from the terrain cache), and the spawner's marker box counts as
-- covered. The run fails unless enemies really spawned and were drawn,
-- terrain was destroyed and the cache took dirty (partial) updates. F6
-- then cycles through every stage and back to the golden's stage, which
-- must have the golden's identity again.

local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local sim = require("src.sim.sim")
local terrain_class = require("src.render.terrain_class")
local palette = require("src.render.palette")
local terrain_view = require("src.render.terrain_view")
local plan = require("src.render.terrain_plan")
local pres = require("config.presentation")
local fx = require("src.render.fx")
local terrain = require("src.sim.terrain")
local conceal = require("src.render.conceal")

local M = {}

-- Pixels of a visible enemy's 24 x 24 box that must differ from the
-- terrain cache for the enemy to count as drawn (a quarter of the box).
M.ENEMY_MIN_PIXELS = 144

-- Loads the replay; returns the check state. opts.ticks (optional) bounds
-- the replay to its first N ticks (checkpoints past them are not reached).
function M.new(path, opts)
  local r = assert(
    serialize.decode(assert(love.filesystem.read(path), "render-check: cannot read " .. path))
  )
  local frames = replay.expand(r.frames)
  local total = #frames
  local limit = opts and opts.ticks
  if limit and limit < total then
    for i = total, limit + 1, -1 do
      frames[i] = nil
    end
  end
  local at = {}
  for _, cp in ipairs(r.checkpoints) do
    at[cp[1]] = cp[2]
  end
  return {
    path = path,
    replay = r,
    frames = frames,
    total_ticks = total,
    stage = r.stage,
    enemies_seen = {},
    enemies_drawn = 0,
    enemies_hidden = 0,
    checkpoints = at,
    checks = 0,
    cells_checked = 0,
    pixels_checked = 0,
    problems = {},
    done = false,
  }
end

-- The InputFrame of tick `tick` (1-based); an idle frame past the end.
function M.frame(rc, tick)
  local code = rc.frames[tick]
  if code then
    return replay.decode_frame(code)
  end
  return replay.decode_frame("......")
end

local function fail(rc, fmt, ...)
  if #rc.problems < 20 then
    rc.problems[#rc.problems + 1] = fmt:format(...)
  end
end

local function classification_frame(rc, lg, st)
  if not rc.canvas then
    rc.canvas = lg.newCanvas(plan.FIELD, plan.FIELD, { dpiscale = 1 })
    rc.canvas:setFilter("nearest", "nearest")
  end
  local tv = st.pres.terrain
  local prev = lg.getCanvas()
  lg.setCanvas(rc.canvas)
  lg.clear(0, 0, 0, 1)
  lg.setColor(1, 1, 1, 1)
  terrain_view.sync(tv, lg, st.world.cells)
  terrain_view.draw_static(tv, lg, 0, 0)
  terrain_view.draw_animated(tv, lg, st.world.cells, st.world.tick, 0, 0)
  terrain_view.draw_canopy(tv, lg, 0, 0)
  lg.setCanvas(prev)
  return rc.canvas:newImageData()
end

local function byte(v)
  return math.floor(v * 255 + 0.5)
end

-- Cells whose world-canvas pixels must equal the terrain cache: no water,
-- forest or ice (animated or canopy), and nothing drawn nearby.
local function free_cells(st)
  local w, p = st.world, st.pres
  local N = plan.N
  local busy = {}
  local function mark_box(x, y, wd, ht)
    for r = math.floor(y / 6) - 1, math.floor((y + ht - 1) / 6) + 1 do
      for c = math.floor(x / 6) - 1, math.floor((x + wd - 1) / 6) + 1 do
        if c >= 0 and r >= 0 and c < N and r < N then
          busy[r * N + c + 1] = true
        end
      end
    end
  end
  local function u(v)
    return math.floor(v * pres.TILE_PX / 256)
  end
  for _, t in ipairs(w.tanks) do
    mark_box(u(t.x), u(t.y), 26, 26) -- sprite + 2 px shadow
    mark_box(u(t.spawn_x) - 4, u(t.spawn_y) - 4, 32, 32) -- spawn marker
  end
  for _, b in ipairs(w.bullets) do
    mark_box(u(b.x) - 4, u(b.y) - 4, 12, 12)
  end
  local m = w.spawner and w.spawner.marker
  if m then
    mark_box(u(m.x) - 4, u(m.y) - 4, 32, 32) -- the enemy spawn marker (G4)
  end
  for _, q in ipairs(p.fx.pool) do
    if q.on then
      local x, y = fx.position(q)
      if x then
        mark_box(x, y, q.w, q.h)
      else
        mark_box(math.floor(q.x / fx.SUB), math.floor(q.y / fx.SUB), q.w, q.h)
      end
    end
  end
  for _, d in ipairs(p.fx.decals) do
    if d.on then
      mark_box(d.x, d.y, d.sprite == "scorch" and 24 or 6, d.sprite == "scorch" and 24 or 6)
    end
  end
  for _, dc in ipairs(p.decor or {}) do
    -- decor (the showcase HQ emblem) covers its box in canvas pixels
    mark_box(dc.x - pres.FIELD_X, dc.y - pres.FIELD_Y, dc.w, dc.h)
  end
  local list = {}
  for i = 1, N * N do
    local code = w.cells[i]
    if
      not busy[i]
      and code ~= terrain.CODE.water
      and code ~= terrain.CODE.forest
      and code ~= terrain.CODE.ice
    then
      list[#list + 1] = i
    end
  end
  return list
end

-- Runs checks 2-4 on the current frame (the world canvas was drawn this
-- frame). `label` names the moment.
function M.check_frame(rc, lg, st, world_canvas, label)
  local pal = palette.get()
  rc.map = rc.map or terrain_class.owner_map(pal)
  if not rc.valid then
    rc.valid = {}
    for _, name in ipairs(pal.names) do
      local c = pal.rgb[name]
      rc.valid[c[1] .. "," .. c[2] .. "," .. c[3]] = true
    end
  end
  -- 2. cells
  local img = classification_frame(rc, lg, st)
  local function px(x, y)
    local r, g, b = img:getPixel(x, y)
    return byte(r), byte(g), byte(b)
  end
  local bad = terrain_class.compare(rc.map, px, st.world.cells)
  rc.cells_checked = rc.cells_checked + plan.N * plan.N
  if #bad > 0 then
    fail(
      rc,
      "%s: %d cell(s) misclassified, first cell %d want %s got %s",
      label,
      #bad,
      bad[1][1],
      tostring(bad[1][2]),
      tostring(bad[1][3])
    )
  end
  -- 3. palette purity of the world canvas
  local wimg = world_canvas:newImageData()
  local ww, wh = wimg:getDimensions()
  local off = 0
  for y = 0, wh - 1 do
    for x = 0, ww - 1 do
      local r, g, b, a = wimg:getPixel(x, y)
      if byte(a) ~= 255 or not rc.valid[byte(r) .. "," .. byte(g) .. "," .. byte(b)] then
        off = off + 1
      end
    end
  end
  rc.pixels_checked = rc.pixels_checked + ww * wh
  if off > 0 then
    fail(rc, "%s: %d world-canvas pixel(s) are not opaque palette colours", label, off)
  end
  -- 4. placement of the cache in the world canvas
  local cache = st.pres.terrain.canvas:newImageData()
  local diff, cells = 0, 0
  for _, i in ipairs(free_cells(st)) do
    cells = cells + 1
    local c, r = (i - 1) % plan.N, math.floor((i - 1) / plan.N)
    for y = r * 6, r * 6 + 5 do
      for x = c * 6, c * 6 + 5 do
        local r1, g1, b1 = cache:getPixel(x, y)
        local r2, g2, b2 = wimg:getPixel(pres.FIELD_X + x, pres.FIELD_Y + y)
        if byte(r1) ~= byte(r2) or byte(g1) ~= byte(g2) or byte(b1) ~= byte(b2) then
          diff = diff + 1
        end
      end
    end
  end
  if diff > 0 or cells < 100 then
    fail(
      rc,
      "%s: terrain cache placement: %d differing pixels over %d free cells",
      label,
      diff,
      cells
    )
  end
  rc.free_cells = (rc.free_cells or 0) + cells
  if rc.stage then
    M.check_enemies(rc, st, wimg, cache, label)
  end
  rc.checks = rc.checks + 1
end

-- Campaign: every enemy on the field that is not under the canopy is drawn
-- at its box (its sprite differs from the terrain cache there).
function M.check_enemies(rc, st, wimg, cache, label)
  local w = st.world
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present ~= false then
      rc.enemies_seen[t.id] = true
      local x0 = math.floor(t.x * pres.TILE_PX / 256)
      local y0 = math.floor(t.y * pres.TILE_PX / 256)
      if conceal.classify(w.cells, x0, y0, 24, 24) ~= "visible" then
        rc.enemies_hidden = rc.enemies_hidden + 1
      else
        local differ = 0
        for y = y0, y0 + 23 do
          for x = x0, x0 + 23 do
            local r1, g1, b1 = cache:getPixel(x, y)
            local r2, g2, b2 = wimg:getPixel(pres.FIELD_X + x, pres.FIELD_Y + y)
            if byte(r1) ~= byte(r2) or byte(g1) ~= byte(g2) or byte(b1) ~= byte(b2) then
              differ = differ + 1
            end
          end
        end
        if differ < M.ENEMY_MIN_PIXELS then
          fail(rc, "%s: enemy %d at (%d, %d) not drawn (%d px differ)", label, t.id, x0, y0, differ)
        else
          rc.enemies_drawn = rc.enemies_drawn + 1
        end
      end
    end
  end
end

-- The app's selection is the golden's (campaign stage or arena identity
-- and tuning). `label` names the moment.
function M.check_identity(rc, st, label)
  local r, h = rc.replay, st.recording.header
  local want, got
  if r.stage then
    want = ("stage %s %sP %s"):format(r.stage, r.players, r.stage_id)
    got = ("stage %s %sP %s"):format(st.world.stage, st.world.players, h.stage_id)
  else
    want = ("arena %s %s"):format(r.arena, r.arena_id or h.arena_id)
    got = ("arena %s %s"):format(st.arena_name, h.arena_id)
  end
  if want ~= got then
    fail(rc, "%s: selection is %s, golden %s", label, got, want)
  end
  if h.tuning_id ~= r.tuning_id then
    fail(rc, "%s: tuning %s, golden %s", label, tostring(h.tuning_id), tostring(r.tuning_id))
  end
  rc.identity_checks = (rc.identity_checks or 0) + 1
end

-- After the F6 cycle: back at the golden's battlefield.
function M.check_cycle_end(rc, st)
  M.check_identity(rc, st, "after the F6 cycle")
end

-- Called after each frame is drawn. Returns true when the run is complete.
function M.after_draw(rc, lg, st, world_canvas)
  local w = st.world
  local expect = rc.checkpoints[w.tick]
  local last = w.tick == #rc.frames
  if expect then
    local got = sim.hash(w)
    if got ~= expect then
      fail(rc, "tick %d: sim hash %s, golden %s", w.tick, got, expect)
    end
    rc.hashes = (rc.hashes or 0) + 1
  end
  if w.tick == 1 then
    M.check_identity(rc, st, "tick 1")
  end
  if expect or last or w.tick == 1 then
    M.check_frame(rc, lg, st, world_canvas, "tick " .. w.tick)
  end
  if last and rc.stage then
    rc.enemies_spawned = w.spawner and w.spawner.spawned or 0
    rc.destroyed_cells = st.counts.destroyed
  end
  return last
end

function M.report(rc, stats)
  local campaign = ""
  if rc.stage then
    local seen = 0
    for _ in pairs(rc.enemies_seen) do
      seen = seen + 1
    end
    -- what the campaign coverage is for (G4 review P2-3)
    if (rc.enemies_spawned or 0) < 1 or seen < 1 then
      fail(rc, "campaign: no enemy spawned")
    end
    if rc.enemies_drawn < 1 then
      fail(rc, "campaign: no visible enemy was checked")
    end
    if (rc.destroyed_cells or 0) < 1 then
      fail(rc, "campaign: no terrain destroyed")
    end
    if (stats.partial or 0) < 1 then
      fail(rc, "campaign: no dirty terrain-cache update")
    end
    campaign = (
      " stage=%02d players=%d stage_id=%s enemies_spawned=%d enemies_checked=%d"
      .. " enemies_drawn=%d enemies_under_canopy=%d terrain_destroyed_cells=%d"
    ):format(
      rc.stage,
      rc.replay.players,
      tostring(rc.replay.stage_id),
      rc.enemies_spawned or 0,
      seen,
      rc.enemies_drawn,
      rc.enemies_hidden,
      rc.destroyed_cells or 0
    )
  end
  local ok = #rc.problems == 0 and rc.checks > 0 and (rc.identity_checks or 0) >= 2
  return (
    "RENDER-CHECK %s replay=%s arena=%s ticks=%d of %d frames_checked=%d hashes=%d"
    .. " identity_checks=%d cells_checked=%d world_pixels_checked=%d free_cells_compared=%d"
    .. " terrain_full=%d terrain_partial=%d missed_event_rebuilds=%d%s problems=%s"
  ):format(
    ok and "OK" or "FAIL",
    rc.path,
    tostring(rc.replay.arena or "-"),
    #rc.frames,
    rc.total_ticks,
    rc.checks,
    rc.hashes or 0,
    rc.identity_checks or 0,
    rc.cells_checked,
    rc.pixels_checked,
    rc.free_cells or 0,
    stats.full,
    stats.partial,
    stats.recovered,
    campaign,
    #rc.problems == 0 and "none" or table.concat(rc.problems, "; ")
  ),
    ok
end

return M
