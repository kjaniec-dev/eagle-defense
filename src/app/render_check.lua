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
--
-- Rules-2 goldens (G5_PLAN §10): the app opens the stage from the golden's
-- header (ctx.entry: carry, item_kinds, seed) exactly as in play. The
-- placement check leaves out only what G5 draws over the terrain: the
-- uncollected power-up's tile, the steel enclosure cells that the Shovel
-- warning blinks to the brick look, and (without comparing) a frame under
-- the grenade flash. Every enclosure cell that is NOT steel in the world
-- stays compared, so the warning cannot paint a wall over a gap (F4). The
-- uncollected power-up must be drawn (it is the only thing above the
-- canopy).
--
-- Scenarios (src/app/render_check_g5.lua): `--render-check=scenario:NAME`
-- runs a synthetic rules-2 stage built through public sim functions:
-- `shovel` (fortify, warning, expiry and a stage restart: the terrain cache
-- is never rebuilt wholesale, recovered = 0) and `worst_case` (the
-- worst-case frame counted against the draw-call and canvas budgets).

local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local rules_mod = require("src.sim.rules")
local sim = require("src.sim.sim")
local terrain_class = require("src.render.terrain_class")
local env = require("src.render.env")
local atlas = require("src.render.atlas")
local palette = require("src.render.palette")
local terrain_view = require("src.render.terrain_view")
local plan = require("src.render.terrain_plan")
local pres = require("config.presentation")
local fx = require("src.render.fx")
local terrain = require("src.sim.terrain")
local conceal = require("src.render.conceal")
local progress_fx = require("src.render.progress_fx")
local items_view = require("src.render.items_view")
local shovel = require("src.sim.shovel")
local scenarios = require("src.app.render_check_g5")

local M = {}

-- Pixels of a visible enemy's 24 x 24 box that must differ from the
-- terrain cache for the enemy to count as drawn (a quarter of the box).
M.ENEMY_MIN_PIXELS = 144

-- Loads the replay; returns the check state. opts.ticks (optional) bounds
-- the replay to its first N ticks (checkpoints past them are not reached).
function M.new(path, opts)
  local scen = scenarios.parse(path)
  local r
  if scen then
    r = scen.replay
  else
    r = assert(
      serialize.decode(assert(love.filesystem.read(path), "render-check: cannot read " .. path))
    )
  end
  local frames = scen and scen.frames or replay.expand(r.frames)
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
    scenario = scen,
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
  if rc.scenario then
    return scenarios.frame(rc, tick)
  end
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
local rc_scratch = {}

-- The Shovel warning state the view draws on this tick, or nil.
function M.warning(out, st)
  local w = st.world
  if not w.prog then
    return nil
  end
  return progress_fx.shovel_warning(
    out,
    w.prog.shovel,
    w.tuning.shovel_warning_ticks,
    w.tick,
    st.pres.fx.flash
  )
end

-- The cell indices a drawn warning covers: the steel cells of `steel`
-- blocks (F4: never a gap, an empty cell or a pending block).
function M.warning_cells(w, warn)
  local list = {}
  for i = 1, shovel.BLOCK_COUNT do
    if warn.blocks[i] == "steel" then
      local _, _, cells = shovel.block(i)
      for _, idx in ipairs(cells) do
        if w.cells[idx] == terrain.CODE.steel then
          list[#list + 1] = idx
        end
      end
    end
  end
  return list
end

-- True while the field-wide grenade flash covers the frame.
local function flash_covers(st)
  local left = st.pres.grenade_left
  return left ~= nil and left > 0 and progress_fx.grenade_look(left, st.pres.fx.flash) ~= nil
end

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
  for _, site in ipairs(p.terrain.fixtures) do
    -- The 6px fixture straddles the middle of its four supporting cells.
    local i = site.index
    busy[i], busy[i + 1], busy[i + N], busy[i + N + 1] = true, true, true, true
  end
  if w.prog then
    -- G5: the uncollected power-up covers its tile; the Shovel warning
    -- covers exactly the enclosure cells that are steel in a `steel` block
    local pu = w.prog.powerup
    if pu then
      mark_box(u(pu.x), u(pu.y), 24, 24)
    end
    local warn = M.warning(rc_scratch, st)
    if warn then
      for _, idx in ipairs(M.warning_cells(w, warn)) do
        busy[idx] = true
      end
    end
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

-- Draw a fresh reference from the stage's profile into the check canvas,
-- independent of the runtime terrain cache and its SpriteBatches.
local function check_environment(rc, lg, st, cache, label, profile)
  local tv = st.pres.terrain
  if tv.profile ~= profile then
    fail(
      rc,
      "%s: stale environment atlas (expected %s, got %s)",
      label,
      profile.terrain,
      tv.profile.terrain
    )
    return
  end
  local image = atlas.image(profile.terrain)
  if tv.batch:getTexture() ~= image or tv.anim:getTexture() ~= image then
    fail(rc, "%s: stale environment batch texture", label)
    return
  end
  if profile.terrain == atlas.TERRAIN then
    return
  end
  local prev = lg.getCanvas()
  lg.setCanvas(rc.canvas)
  lg.clear(0, 0, 0, 1)
  lg.setColor(1, 1, 1, 1)
  for _, op in ipairs(plan.all_static(st.world.cells, tv.orig, profile.variant)) do
    local quad = atlas.subquad(profile.terrain, op.s, op.v, op.f, op.sx, op.sy, op.w, op.h)
    lg.draw(image, quad, op.x, op.y)
  end
  lg.setCanvas(prev)
  local expected = rc.canvas:newImageData()
  if expected:getString() ~= cache:getString() then
    fail(rc, "%s: stale environment terrain cache pixels", label)
  end
  expected:release()
  rc.environment_checks = (rc.environment_checks or 0) + 1
end

-- Runs checks 2-4 on the current frame (the world canvas was drawn this
-- frame). `label` names the moment.
function M.check_frame(rc, lg, st, world_canvas, label)
  local pal = palette.get()
  local profile = env.profile(st.env or "classic")
  if rc.map_profile ~= profile then
    rc.map, rc.map_profile = terrain_class.owner_map(pal, profile.groups), profile
  end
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
  check_environment(rc, lg, st, cache, label, profile)
  local diff, cells = 0, 0
  local flashed = st.world.prog ~= nil and flash_covers(st)
  for _, i in ipairs(flashed and {} or free_cells(st)) do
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
  if flashed then
    rc.flash_frames = (rc.flash_frames or 0) + 1
  end
  if diff > 0 or (cells < 100 and not flashed) then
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
  if st.world.prog then
    M.check_g5(rc, st, wimg, cache, label, flashed)
    if rules_mod.has_stun(st.world.rules) and not flashed then
      M.check_stun(rc, st, wimg, label)
    end
  end
  rc.checks = rc.checks + 1
end

-- Pixels of the power-up's 20 x 20 icon that must differ from the terrain
-- cache for it to count as drawn.
M.POWERUP_MIN_PIXELS = 144

local function box_differs(cache, wimg, x0, y0, wd, ht)
  local differ = 0
  for y = y0, y0 + ht - 1 do
    for x = x0, x0 + wd - 1 do
      local r1, g1, b1 = cache:getPixel(x, y)
      local r2, g2, b2 = wimg:getPixel(pres.FIELD_X + x, pres.FIELD_Y + y)
      if byte(r1) ~= byte(r2) or byte(g1) ~= byte(g2) or byte(b1) ~= byte(b2) then
        differ = differ + 1
      end
    end
  end
  return differ
end

-- Rules 2 (G5_PLAN §8.4, F4): the uncollected power-up is drawn at its tile
-- (above the canopy, so always); every cell the Shovel warning covers is
-- steel in the world and shows the brick look; `flashed` frames (the grenade
-- flash covers the field) are not compared pixel by pixel.
function M.check_g5(rc, st, wimg, cache, label, flashed)
  local w = st.world
  rc.g5_checks = (rc.g5_checks or 0) + 1
  local pu = w.prog.powerup
  if pu and not flashed then
    local out = {}
    local pb = items_view.powerup_box(out, w, pres.FIELD_X, pres.FIELD_Y, st.pres.fx.flash)
    local differ = box_differs(cache, wimg, pb.x - pres.FIELD_X, pb.y - pres.FIELD_Y, 20, 20)
    if differ < M.POWERUP_MIN_PIXELS then
      fail(rc, "%s: power-up %s not drawn (%d px differ)", label, pu.kind, differ)
    else
      rc.powerups_drawn = (rc.powerups_drawn or 0) + 1
      rc.powerup_kinds = rc.powerup_kinds or {}
      rc.powerup_kinds[pu.kind] = true
    end
  end
  local warn = M.warning({}, st)
  if warn and not flashed then
    rc.warning_frames = (rc.warning_frames or 0) + 1
    if warn.on then
      for _, idx in ipairs(M.warning_cells(w, warn)) do
        local c, r = (idx - 1) % plan.N, math.floor((idx - 1) / plan.N)
        local differ = box_differs(cache, wimg, c * 6, r * 6, 6, 6)
        if differ == 0 then
          fail(rc, "%s: shovel warning cell %d shows no brick look", label, idx)
        else
          rc.warning_cells_drawn = (rc.warning_cells_drawn or 0) + 1
        end
      end
    end
  end
end

-- Rules 3 (G6): a stunned player that is not under the canopy shows the ice
-- tint, steady in every flash mode: the world canvas holds at least
-- M.STUN_MIN_PIXELS pixels of the ice ramp (ice2, ice3) inside its box.
M.STUN_MIN_PIXELS = 12

function M.check_stun(rc, st, wimg, label)
  local w = st.world
  local pal = palette.get()
  local want = {}
  for _, name in ipairs({ "ice2", "ice3" }) do
    local c = pal.rgb[name]
    want[c[1] * 65536 + c[2] * 256 + c[3]] = true
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.present and (t.stun or 0) > 0 then
      local x0 = math.floor(t.x * pres.TILE_PX / 256)
      local y0 = math.floor(t.y * pres.TILE_PX / 256)
      if conceal.classify(w.cells, x0, y0, 24, 24) == "visible" then
        rc.stun_checked = (rc.stun_checked or 0) + 1
        local n = 0
        for y = y0, y0 + 23 do
          for x = x0, x0 + 23 do
            local r1, g1, b1 = wimg:getPixel(pres.FIELD_X + x, pres.FIELD_Y + y)
            if want[byte(r1) * 65536 + byte(g1) * 256 + byte(b1)] then
              n = n + 1
            end
          end
        end
        if n >= M.STUN_MIN_PIXELS then
          rc.stun_drawn = (rc.stun_drawn or 0) + 1
        else
          fail(rc, "%s: stunned player %d shows no ice tint (%d px)", label, t.id, n)
        end
      end
    end
  end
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
    want = ("stage %s %sP %s"):format(r.stage, r.players, r.stage_id or h.stage_id)
    got = ("stage %s %sP %s"):format(st.world.stage, st.world.players, h.stage_id)
  else
    want = ("arena %s %s"):format(r.arena, r.arena_id or h.arena_id)
    got = ("arena %s %s"):format(st.arena_name, h.arena_id)
  end
  if want ~= got then
    fail(rc, "%s: selection is %s, golden %s", label, got, want)
  end
  if r.tuning_id and h.tuning_id ~= r.tuning_id then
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
  rc.st = st
  local expect = rc.checkpoints[w.tick]
  local last = w.tick == #rc.frames
  if not last and not rc.scenario and st.stage_frozen and st:stage_frozen() then
    -- G5 review P2-3: a finished rules-2 stage is frozen at its outcome, so
    -- the recorded ticks after the outcome (idle ticks in the golden's last
    -- checkpoint period) are never played by the app: the outcome tick is
    -- the last one. The sim itself still replays all of them (replay.verify
    -- in the sim specs); the frozen tick is reported as `frozen_at`.
    last = true
    rc.frozen_at = w.tick
  end
  if rc.scenario then
    -- a scenario ends by itself (its own ticks and restarts); `last` is the
    -- tick the generic checks also run on
    last = scenarios.step(rc, lg, st, world_canvas, M)
    w = st.world
  end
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
  if last and rc.stage and not rc.scenario then
    rc.enemies_spawned = w.spawner and w.spawner.spawned or 0
    rc.destroyed_cells = st.counts.destroyed
  end
  return last
end

function M.report(rc, stats)
  local campaign = ""
  if rc.environment_checks then
    campaign = " environment_checks=" .. rc.environment_checks
  end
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
    if (rc.partial_total or stats.partial or 0) < 1 then
      fail(rc, "campaign: no dirty terrain-cache update")
    end
    campaign = campaign
      .. (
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
  local g5 = ""
  local prog = rules_mod.has_progression(rc.replay.rules)
  if prog then
    local kinds = {}
    for k in pairs(rc.powerup_kinds or {}) do
      kinds[#kinds + 1] = k
    end
    table.sort(kinds)
    g5 = (
      " rules=%d powerup_frames=%d powerup_kinds=%s warning_frames=%d warning_cells=%d"
      .. " grenade_flash_frames=%d"
    ):format(
      rc.replay.rules,
      rc.powerups_drawn or 0,
      #kinds > 0 and table.concat(kinds, "+") or "-",
      rc.warning_frames or 0,
      rc.warning_cells_drawn or 0,
      rc.flash_frames or 0
    )
    if rules_mod.has_stun(rc.replay.rules) then
      g5 = g5 .. (" stun_checked=%d stun_drawn=%d"):format(rc.stun_checked or 0, rc.stun_drawn or 0)
    end
    if rc.scenario then
      g5 = g5 .. scenarios.report_fields(rc)
    end
  end
  local recovered = rc.recovered_total or stats.recovered
  if recovered > 0 and prog then
    fail(rc, "the terrain cache needed %d missed-event rebuild(s)", recovered)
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
    rc.full_total or stats.full,
    rc.partial_total or stats.partial,
    recovered,
    campaign .. g5 .. (rc.frozen_at and (" frozen_at=%d"):format(rc.frozen_at) or ""),
    #rc.problems == 0 and "none" or table.concat(rc.problems, "; ")
  ),
    ok
end

return M
