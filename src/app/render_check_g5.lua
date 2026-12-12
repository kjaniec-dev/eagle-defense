-- G5 render-check scenarios (G5_PLAN §10, §12): synthetic rules-2 stages for
-- the real-app render check (src/app/render_check.lua),
-- `love . --render-check=scenario:NAME`. A scenario opens a real campaign
-- stage under rules 2 and plays it with the deterministic stage bot (no
-- power-up collection, so only the scenario places power-ups). The world is
-- changed between ticks through public sim functions only (powerups.place; a
-- player standing on it collects it in the next tick's pickup phase), the
-- way the tests build worlds. The one exception is named where it happens:
-- the worst-case frame marks three enemies as carriers directly, because a
-- play-through cannot keep the 4th, 11th and 18th roster entries on the
-- field together.
--
--   shovel      a Shovel pickup, the warning blink in both looks, the expiry
--               and a stage restart. The terrain cache must follow every
--               change as a partial redraw: never a wholesale rebuild
--               (recovered = 0), and exactly one full build per stage.
--   worst_case  the deterministic worst-case frame: two shields, a power-up
--               on the field, Shovel steel with the warning blink on, the
--               Clock tint on the frozen enemies, three carriers and the
--               full 2P rules-2 HUD (every effect bar), drawn through the
--               real presentation. Its draw calls and canvas switches are
--               counted against the budgets (src/app/perf.lua BUDGET, never
--               relaxed), the items atlas must add at most ITEMS_BATCHES_MAX
--               batches over the same frame without it, and the lighting
--               and emissive passes must still draw every stamp as one
--               batch from the one stamp atlas.
--
-- The pure helpers (names, budget verdicts, batch runs) are tested in
-- tests/app/render_check_g5_spec.lua; the drawing needs the real app.

local replay = require("src.sim.replay")
local powerups = require("src.sim.powerups")
local shovel = require("src.sim.shovel")
local progress_fx = require("src.render.progress_fx")
local units = require("src.sim.units")
local terrain = require("src.sim.terrain")

local M = {}

-- At most this many batches (draw calls) may come from the items atlas: one
-- per layer, measured by the worst-case frame: the tank shield rings (tanks
-- layer), the power-up (above the forest canopy), the shade silhouettes of
-- both (one run in the erase pass) and the HUD effect icons. This is the
-- minimum: the layers are drawn in a fixed order with other sprites between
-- them (the canopy separates rings from power-up) and the shade mask and the
-- HUD are separate canvases, so no two of the four can merge. The plan's
-- "at most two" (G5_PLAN §8.7, §12) was too optimistic. [implementation
-- finding, flagged for the independent review]
M.ITEMS_BATCHES_MAX = 4

M.SCENARIOS = {
  shovel = { stage = 1, players = 1, ticks = 3600, seed = 20261210 },
  worst_case = { stage = 2, players = 2, ticks = 3600, seed = 20261210 },
  -- G6 (rules 3): the same frame with both players stunned and a controller
  -- notice in the strip, counted against the same budgets
  worst_case_r3 = { stage = 2, players = 2, ticks = 3600, seed = 20261210, rules = 3 },
}

-- The scenario of a `--render-check=` argument ("scenario:NAME"), or nil for
-- a replay path. Returns { name, replay, frames, state }.
function M.parse(path)
  local name = path:match("^scenario:(.+)$")
  if not name then
    return nil
  end
  local def = M.SCENARIOS[name]
  if not def then
    error("render-check: unknown scenario '" .. name .. "' (shovel, worst_case, worst_case_r3)", 0)
  end
  local frames = {}
  for i = 1, def.ticks do
    frames[i] = "......"
  end
  return {
    name = name,
    def = def,
    frames = frames,
    state = { phase = "wait", steps = 0 },
    replay = {
      stage = def.stage,
      players = def.players,
      rules = def.rules or 2,
      seed = def.seed,
      item_kinds = {},
      checkpoints = {},
      frames = {},
    },
  }
end

-- The bot's InputFrame for the next tick of the scenario's live world (idle
-- until the app state exists or while the stage is over).
function M.frame(rc, _tick)
  local st = rc.st
  local sc = rc.scenario
  if not st or not st.world or st.world.outcome then
    return replay.decode_frame("......")
  end
  sc.bot = sc.bot or require("src.app.stage_bot").new()
  return require("src.app.perf").stage_frame(sc.bot, st.world)
end

-- ---------------------------------------------------------------- pure

-- Runs of consecutive draws with the same (canvas, image) in `trace` (a list
-- of { canvas, image } in draw order) that draw `image` into `canvas`.
-- LÖVE merges consecutive draws of one texture into one batch, so a pass
-- that draws every stamp from one atlas is exactly one run; a foreign draw
-- in between, or a stamp from another image, splits it.
function M.runs(trace, canvas, image)
  local runs, prev = 0, false
  for _, e in ipairs(trace) do
    local match = e.canvas == canvas and e.image == image
    if match and not prev then
      runs = runs + 1
    end
    prev = match
  end
  return runs
end

-- Draws into `canvas` in `trace`.
function M.draws_into(trace, canvas)
  local n = 0
  for _, e in ipairs(trace) do
    if e.canvas == canvas then
      n = n + 1
    end
  end
  return n
end

-- Budget problems of the worst-case frame. `a` = the frame's stats
-- { drawcalls, canvasswitches }, `b` = the same frame without the items
-- atlas, `budget` = { draw_calls, canvas_switches } (perf.BUDGET).
function M.budget_problems(a, b, budget)
  local out = {}
  if a.drawcalls > budget.draw_calls then
    out[#out + 1] = ("worst-case frame: %d draw calls > %d"):format(a.drawcalls, budget.draw_calls)
  end
  if a.canvasswitches > budget.canvas_switches then
    out[#out + 1] = ("worst-case frame: %d canvas switches > %d"):format(
      a.canvasswitches,
      budget.canvas_switches
    )
  end
  local added = a.drawcalls - b.drawcalls
  if added > M.ITEMS_BATCHES_MAX then
    out[#out + 1] = ("the items atlas adds %d batches > %d"):format(added, M.ITEMS_BATCHES_MAX)
  end
  return out
end

-- ------------------------------------------------------------ shovel

local function player(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot and t.present then
      return t
    end
  end
end

local function copy_stats(s)
  return { full = s.full, partial = s.partial, recovered = s.recovered }
end

local function warn_state(st)
  local w = st.world
  return progress_fx.shovel_warning(
    {},
    w.prog.shovel,
    w.tuning.shovel_warning_ticks,
    w.tick,
    st.pres.fx.flash
  )
end

local function steel_cells(w)
  local n = 0
  for i = 1, shovel.BLOCK_COUNT do
    local _, _, cells = shovel.block(i)
    for _, idx in ipairs(cells) do
      if w.cells[idx] == terrain.CODE.steel then
        n = n + 1
      end
    end
  end
  return n
end

local function fail(rc, fmt, ...)
  if #rc.problems < 20 then
    rc.problems[#rc.problems + 1] = fmt:format(...)
  end
end

-- One step of the shovel scenario after a drawn frame. Returns true when it
-- is complete.
local function shovel_step(rc, lg, st, world_canvas, rcm)
  local sc = rc.scenario
  local S = sc.state
  local w = st.world
  local stats = st.pres.terrain.stats
  local ph = S.phase
  if ph == "wait" then
    local t = player(w, 1)
    if w.tick >= 20 and t and not w.outcome then
      S.base = copy_stats(stats)
      powerups.place(w, "shovel", t.x, t.y)
      S.phase = "fortify"
    end
  elseif ph == "fortify" then
    if w.prog.shovel.left > 0 then
      S.fortified_cells = steel_cells(w)
      if S.fortified_cells < 1 then
        fail(rc, "shovel: no steel enclosure cell after the pickup")
      end
      -- the change is a partial redraw of the 32 cells, not a rebuild
      rcm.check_frame(rc, lg, st, world_canvas, "shovel fortified")
      S.fortify_partial = stats.partial - S.base.partial
      if S.fortify_partial < 1 then
        fail(rc, "shovel: fortify did not redraw the terrain cache (partial updates +0)")
      end
      S.phase = "warn_on"
    end
  elseif ph == "warn_on" or ph == "warn_off" then
    local warn = warn_state(st)
    if warn and warn.on == (ph == "warn_on") then
      rcm.check_frame(
        rc,
        lg,
        st,
        world_canvas,
        ph == "warn_on" and "shovel warning, brick look" or "shovel warning, steel look"
      )
      S.phase = ph == "warn_on" and "warn_off" or "expire"
      S.warn_checks = (S.warn_checks or 0) + 1
    end
  elseif ph == "expire" then
    if w.prog.shovel.left == 0 then
      S.expired_at = w.tick
      S.phase = "restored"
    end
  elseif ph == "restored" then
    if w.tick >= S.expired_at + 2 then
      rcm.check_frame(rc, lg, st, world_canvas, "shovel expired, enclosure restored")
      S.restore_partial = stats.partial - S.base.partial - S.fortify_partial
      if S.restore_partial < 1 then
        fail(rc, "shovel: the restore did not redraw the terrain cache (partial updates +0)")
      end
      S.before = copy_stats(stats)
      S.enemies_spawned = w.spawner and w.spawner.spawned or 0
      S.destroyed = st.counts.destroyed
      st:keypressed("f2") -- the stage restarts: a new world and presentation
      S.phase = "restart"
    end
  elseif ph == "restart" then
    if w.tick >= 3 then
      rcm.check_frame(rc, lg, st, world_canvas, "after the stage restart")
      S.after = copy_stats(stats)
      S.phase = "done"
    end
  end
  S.steps = S.steps + 1
  if S.phase ~= "done" and S.steps > sc.def.ticks + 200 then
    fail(rc, "shovel: scenario incomplete in phase '%s' after %d ticks", S.phase, S.steps)
    S.phase = "done"
  end
  if S.phase == "done" then
    if S.before then
      rc.recovered_total = S.before.recovered + (S.after and S.after.recovered or 0)
      rc.partial_total = S.before.partial + (S.after and S.after.partial or 0)
      rc.full_total = S.before.full + (S.after and S.after.full or 0)
      if S.before.full ~= 1 or (S.after and S.after.full ~= 1) then
        fail(
          rc,
          "shovel: terrain cache full builds %d before the restart, %s after (one per stage)",
          S.before.full,
          tostring(S.after and S.after.full)
        )
      end
    end
    rc.enemies_spawned = S.enemies_spawned or 0
    rc.destroyed_cells = S.destroyed or 0
    rc.recovered_total = rc.recovered_total or 0
    return true
  end
  return false
end

-- --------------------------------------------------------- worst case

local function pick_carriers(w)
  local enemies = {}
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present and not t.carrier then
      enemies[#enemies + 1] = t
    end
  end
  -- different archetypes first (a derived tint image per archetype)
  local chosen, seen, rest = {}, {}, {}
  for _, t in ipairs(enemies) do
    if not seen[t.archetype] and #chosen < 3 then
      seen[t.archetype] = true
      chosen[#chosen + 1] = t
    else
      rest[#rest + 1] = t
    end
  end
  for _, t in ipairs(rest) do
    if #chosen < 3 then
      chosen[#chosen + 1] = t
    end
  end
  return chosen, #enemies - #chosen
end

-- A free power-up tile far from both players (>= 3 tiles).
local function far_tile(w)
  local best
  for _, c in ipairs(powerups.candidates(w)) do
    local far = true
    for _, t in ipairs(w.tanks) do
      if t.kind == "player" and t.present then
        local d = math.max(math.abs(t.x - c.x), math.abs(t.y - c.y))
        if d < 3 * units.TILE then
          far = false
        end
      end
    end
    if far then
      best = best or c
      -- the tile nearest the field centre keeps the item clear of the HUD
      if math.abs(c.x - units.FIELD / 2) + math.abs(c.y - units.FIELD / 2) < 4 * units.TILE then
        return c
      end
    end
  end
  return best
end

local function draw_stats(rc)
  local lg = love.graphics
  local s0 = lg.getStats()
  rc.draw_frame()
  local s1 = lg.getStats()
  return {
    drawcalls = s1.drawcalls - s0.drawcalls,
    canvasswitches = s1.canvasswitches - s0.canvasswitches,
  }
end

-- Runs `fn` with love.graphics.draw wrapped: records { canvas, image } of
-- every draw, and drops (does not draw) the images in `skip`. Returns the
-- trace and the number of skipped draws.
-- luacheck: push ignore 122 (the wrapper replaces love.graphics.draw for one frame)
local function traced(fn, skip)
  local lg = love.graphics
  local orig = lg.draw
  local trace, skipped = {}, 0
  lg.draw = function(img, ...)
    if skip and skip[img] then
      skipped = skipped + 1
      return
    end
    trace[#trace + 1] = { canvas = lg.getCanvas(), image = img }
    return orig(img, ...)
  end
  local ok, err = pcall(fn)
  lg.draw = orig
  if not ok then
    error(err, 0)
  end
  return trace, skipped
end
-- luacheck: pop

local function canvas_named(view, name)
  for _, c in ipairs(view.internal_canvases()) do
    if c[1] == name then
      return c[2]
    end
  end
end

-- Draws and counts the worst-case frame (see the header).
local function measure(rc)
  local view = require("src.render.arena_view")
  local atlas = require("src.render.atlas")
  local post_mod = require("src.render.post")
  local perf = require("src.app.perf")
  local S = rc.scenario.state
  -- warm-up: derived images, the stamp atlas and pools are built up front
  rc.draw_frame()
  rc.draw_frame()
  local trace = traced(function()
    S.full = draw_stats(rc)
  end)
  local post = view.post_state()
  local items = { [atlas.image(atlas.ITEMS)] = true }
  if post and post.lights ~= false then
    local sil = post_mod.silhouettes(post, love.graphics)
    if sil and sil.items then
      items[sil.items] = true
    end
  end
  local _, skipped = traced(function()
    S.noitems = draw_stats(rc)
  end, items)
  S.items_skipped = skipped
  rc.draw_frame() -- leaves the full frame on the world canvas for the checks
  for _, p in ipairs(M.budget_problems(S.full, S.noitems, perf.BUDGET)) do
    fail(rc, "%s", p)
  end
  if skipped < 3 then
    fail(
      rc,
      "worst-case frame: only %d items-atlas draws (the frame is not the worst case)",
      skipped
    )
  end
  -- the lighting and emissive passes: every stamp from the one stamp atlas,
  -- in one run each
  local light, emissive = canvas_named(view, "light"), canvas_named(view, "emissive")
  local atlas_img = post and post.stamp_image
  S.light_draws = light and M.draws_into(trace, light) or 0
  S.emissive_draws = emissive and M.draws_into(trace, emissive) or 0
  S.light_runs = (light and atlas_img) and M.runs(trace, light, atlas_img) or 0
  S.emissive_runs = (emissive and atlas_img) and M.runs(trace, emissive, atlas_img) or 0
  if S.light_runs ~= 1 then
    fail(rc, "lighting pass: %d stamp batches (expected 1)", S.light_runs)
  end
  if S.emissive_runs ~= 1 then
    fail(rc, "emissive pass: %d stamp batches (expected 1)", S.emissive_runs)
  end
end

local function worst_step(rc, lg, st, world_canvas, rcm)
  local sc = rc.scenario
  local S = sc.state
  local w = st.world
  local prog = w.prog
  local ph = S.phase
  local p1, p2 = player(w, 1), player(w, 2)
  local sh = prog.shovel
  local warn = warn_state(st)
  if ph == "wait" then
    if w.tick >= 20 and p1 and not w.outcome then
      powerups.place(w, "shovel", p1.x, p1.y)
      S.phase = "shovel"
    end
  elseif ph == "shovel" then
    -- the Shovel's warning window opens with 180 ticks left; the other
    -- effects (600 ticks) are started inside it
    if sh.left > 0 and sh.left <= w.tuning.shovel_warning_ticks - 10 and p1 then
      powerups.place(w, "helmet", p1.x, p1.y)
      S.phase = "helmet2"
    end
  elseif ph == "helmet2" then
    if p2 then
      powerups.place(w, "helmet", p2.x, p2.y)
      S.phase = "clock"
    end
  elseif ph == "clock" then
    if p1 then
      powerups.place(w, "clock", p1.x, p1.y)
      S.phase = "settle"
    end
  elseif ph == "settle" then
    local carriers = pick_carriers(w)
    local s1, s2 = p1 and p1.shield or 0, p2 and p2.shield or 0
    local _, spare = pick_carriers(w)
    if
      prog.clock > 0
      and s1 > 0
      and s2 > 0
      and #carriers == 3
      and spare >= 1
      and warn
      and warn.on
    then
      local tile = far_tile(w)
      if not tile then
        fail(rc, "worst case: no free power-up tile")
      else
        powerups.place(w, "star", tile.x, tile.y)
      end
      -- the one direct mark: three enemies become carriers (the roster
      -- positions 4, 11 and 18 are never on the field together)
      local _, frozen = pick_carriers(w)
      for _, t in ipairs(carriers) do
        t.carrier = true
      end
      if require("src.sim.rules").has_stun(w.rules) then
        -- G6: the other direct mark: both players stunned (tint, HUD STUN row and
        -- STUNNED status) and a burst of controller notices in the strip
        p1.stun, p2.stun = w.tuning.stun_ticks, w.tuning.stun_ticks
        S.stunned = 2
        local notes = {
          "PAD 2 SPARE: PRESS FIRE TO JOIN",
          "P2 PAD LOST",
          "P1 PAD JOINED",
          "PAD NEUTRAL FIRST",
        }
        st.debug_strip = true
        st.pad_status = { text = table.concat(notes, "  "), notes = notes, ttl = 240 }
        S.notices = #notes
      end
      S.shields = 2
      S.carriers = #carriers
      S.frozen = frozen
      S.steel_cells = steel_cells(w)
      S.clock = prog.clock
      S.shovel_left = sh.left
      S.warn_on = true
      measure(rc)
      rcm.check_frame(rc, lg, st, world_canvas, "worst-case frame")
      S.phase = "done"
    end
  end
  S.steps = S.steps + 1
  if S.phase ~= "done" and S.steps > sc.def.ticks then
    fail(rc, "worst case: scenario incomplete in phase '%s' after %d ticks", S.phase, S.steps)
    S.phase = "done"
  end
  if S.phase == "done" then
    rc.enemies_spawned = w.spawner and w.spawner.spawned or 0
    rc.destroyed_cells = st.counts.destroyed
    rc.recovered_total = st.pres.terrain.stats.recovered
    return true
  end
  return false
end

-- One scenario step after a drawn frame (the world is the app state's, the
-- frame is already on the world canvas). Returns true when the run is done.
function M.step(rc, lg, st, world_canvas, rcm)
  if rc.scenario.name == "shovel" then
    return shovel_step(rc, lg, st, world_canvas, rcm)
  end
  return worst_step(rc, lg, st, world_canvas, rcm)
end

-- Report fields of a scenario (appended to the RENDER-CHECK line).
function M.report_fields(rc)
  local S = rc.scenario.state
  if rc.scenario.name == "shovel" then
    return (
      " scenario=shovel steel_cells=%d fortify_partial=%d restore_partial=%d warning_checks=%d"
      .. " restart_full_builds=%d"
    ):format(
      S.fortified_cells or 0,
      S.fortify_partial or 0,
      S.restore_partial or 0,
      S.warn_checks or 0,
      S.after and S.after.full or 0
    )
  end
  local f, n = S.full or {}, S.noitems or {}
  local perf = require("src.app.perf")
  return (
    " scenario=%s shields=%d carriers=%d frozen_enemies=%d shovel_steel_cells=%d"
    .. " clock_left=%d shovel_left=%d draw_calls=%d/%d canvas_switches=%d/%d"
    .. " draw_calls_without_items=%d items_batches_added=%d/%d items_draws=%d"
    .. " light_stamp_batches=%d emissive_stamp_batches=%d light_draws=%d emissive_draws=%d"
  ):format(
    rc.scenario.name,
    S.shields or 0,
    S.carriers or 0,
    S.frozen or 0,
    S.steel_cells or 0,
    S.clock or 0,
    S.shovel_left or 0,
    f.drawcalls or -1,
    perf.BUDGET.draw_calls,
    f.canvasswitches or -1,
    perf.BUDGET.canvas_switches,
    n.drawcalls or -1,
    (f.drawcalls or 0) - (n.drawcalls or 0),
    M.ITEMS_BATCHES_MAX,
    S.items_skipped or 0,
    S.light_runs or 0,
    S.emissive_runs or 0,
    S.light_draws or 0,
    S.emissive_draws or 0
  ) .. (" stunned=%d notices=%d"):format(S.stunned or 0, S.notices or 0)
end

return M
