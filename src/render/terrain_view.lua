-- Terrain rendering (G3_PLAN §6, clarification C4): the LÖVE adapter that
-- executes src/render/terrain_plan.lua operations.
--
--   * Static cache: a 312 x 312 canvas (DPI 1, nearest, rgba8) holding the
--     ground, brick, steel, block, ice and wall shadows; water at frame 1.
--     Built in full on arena load. A terrain_destroyed event marks the
--     destroyed cells and their full 8-neighbourhood (steel: the whole plate
--     and its neighbourhood) dirty; `sync` redraws exactly those cells,
--     ground first, under a scissor around them.
--   * Missed-event recovery: the view keeps a presentation copy of the
--     codes it last drew. After the dirty redraw, `sync` compares that copy
--     with the world's cells; any difference (an event that never arrived)
--     triggers a full rebuild, so stale pixels cannot survive a frame.
--   * Shovel (G5 §5.6.7): a terrain_changed event (the enclosure turned to
--     steel or back to fresh brick) dirties its cells like a destruction
--     (steel: whole plates) and re-bases the presentation's original-code
--     copy of those cells, so neighbouring bricks do not read the steel
--     block as a destroyed wall. The cache is never rebuilt wholesale.
--   * Animated layer: water (frames, lapping foam) and ice glints, one
--     SpriteBatch per tick, drawn over the cache; with a `warn` state the
--     steel enclosure's brick-look blink joins the same batch (F4).
--   * Canopy: forest drawn above tanks and bullets from its own canvas
--     (forest never changes; rebuilt with the cache).
--
-- All of this is a derived renderer cache: it lives in presentation state,
-- never on the world table (C8), and only reads `cells`.

local plan = require("src.render.terrain_plan")
local atlas = require("src.render.atlas")
local env = require("src.render.env")

local M = {}

local function copy(cells)
  local out = {}
  for i = 1, plan.N * plan.N do
    out[i] = cells[i]
  end
  return out
end

-- A new view for an arena whose initial codes are `cells` (read only).
-- `opts.fault_no_recovery` (debug fault flag, mutation proof only) disables
-- the missed-event check. `opts.reuse` (an earlier view, benchmark
-- restarts only, G4 C6) hands over its canvases and sprite batches, so a
-- restart rebuilds the cache in place and texture memory stays constant.
function M.new(cells, opts)
  opts = opts or {}
  local profile = opts.profile or env.profile("classic")
  local old = opts.reuse
  if old and old.profile.terrain ~= profile.terrain then
    old = nil
  end
  local view = {
    profile = profile,
    orig = copy(cells), -- arena-load codes: tells broken faces from perimeter
    drawn = nil, -- codes the cache shows; nil = full build pending
    dirty = {}, -- set of cell indices to redraw
    stats = { full = 0, partial = 0, recovered = 0, cells_redrawn = 0 },
    no_recovery = opts.fault_no_recovery == true,
    anim_tick = nil,
    fixtures = {},
    canvas = old and old.canvas,
    canopy = old and old.canopy,
    batch = old and old.batch,
    anim = old and old.anim,
  }
  if old then
    old.canvas, old.canopy, old.batch, old.anim = nil, nil, nil, nil
  end
  return view
end

function M.release(view)
  if view.batch then
    view.batch:release()
    view.anim:release()
    view.canvas:release()
    view.canopy:release()
    view.canvas, view.canopy, view.batch, view.anim = nil, nil, nil, nil
  end
end

-- Presentation update for one sim event (pure: marks cells dirty).
function M.on_event(view, e)
  if e.type == "terrain_destroyed" then
    plan.dirty(e.cells, e.terrain == "steel", view.dirty)
  elseif e.type == "terrain_changed" then
    local code = e.to == "steel" and plan.STEEL or plan.BRICK
    for _, i in ipairs(e.cells) do
      view.orig[i] = code
    end
    plan.dirty(e.cells, e.to == "steel", view.dirty)
  end
end

local function ensure(view, lg)
  if not view.canvas then
    view.canvas = lg.newCanvas(plan.FIELD, plan.FIELD, { dpiscale = 1 })
    view.canvas:setFilter("nearest", "nearest")
    view.canopy = lg.newCanvas(plan.FIELD, plan.FIELD, { dpiscale = 1 })
    view.canopy:setFilter("nearest", "nearest")
    local img = atlas.image(view.profile.terrain)
    view.batch = lg.newSpriteBatch(img, 4096, "dynamic")
    view.anim = lg.newSpriteBatch(img, 4096, "stream")
  end
end

local function add_ops(view, batch, ops)
  for _, o in ipairs(ops) do
    batch:add(atlas.subquad(view.profile.terrain, o.s, o.v, o.f, o.sx, o.sy, o.w, o.h), o.x, o.y)
  end
end

local function full(view, lg, cells, keep)
  local prev = lg.getCanvas()
  lg.setCanvas(view.canvas)
  lg.clear(0, 0, 0, 1)
  lg.setColor(1, 1, 1, 1)
  view.batch:clear()
  add_ops(view, view.batch, plan.all_static(cells, view.orig, view.profile.variant))
  lg.draw(view.batch, 0, 0)
  lg.setCanvas(view.canopy)
  lg.clear(0, 0, 0, 0)
  view.batch:clear()
  add_ops(view, view.batch, plan.canopy_ops(cells, nil, view.profile.variant))
  lg.draw(view.batch, 0, 0)
  if not keep then
    lg.setCanvas(prev)
  end
  view.drawn = copy(cells)
  if view.profile.fixtures then
    view.fixtures = plan.fixtures(cells, view.profile.fixtures)
  end
  view.dirty = {}
  view.stats.full = view.stats.full + 1
end

local function partial(view, lg, cells, keep)
  local list = plan.sorted(view.dirty)
  if #list == 0 then
    return
  end
  local ops = {}
  local x0, y0, x1, y1 = math.huge, math.huge, -1, -1
  for _, i in ipairs(list) do
    local c, r = (i - 1) % plan.N, math.floor((i - 1) / plan.N)
    plan.static_ops(cells, view.orig, c, r, ops, view.profile.variant)
    x0, y0 = math.min(x0, c), math.min(y0, r)
    x1, y1 = math.max(x1, c), math.max(y1, r)
    view.drawn[i] = cells[i]
  end
  local prev = lg.getCanvas()
  lg.setCanvas(view.canvas)
  lg.setScissor(
    x0 * plan.CELL,
    y0 * plan.CELL,
    (x1 - x0 + 1) * plan.CELL,
    (y1 - y0 + 1) * plan.CELL
  )
  lg.setColor(1, 1, 1, 1)
  view.batch:clear()
  add_ops(view, view.batch, ops)
  lg.draw(view.batch, 0, 0)
  lg.setScissor()
  if not keep then
    lg.setCanvas(prev)
  end
  view.dirty = {}
  if view.profile.fixtures then
    view.fixtures = plan.fixtures(cells, view.profile.fixtures)
  end
  view.stats.partial = view.stats.partial + 1
  view.stats.cells_redrawn = view.stats.cells_redrawn + #list
end

-- Brings the cache up to date with `cells` (called once per drawn frame,
-- before the terrain is drawn). Returns true if a missed-event rebuild ran.
-- With `keep`, the target canvas is left on the cache after a redraw (the
-- caller sets its own target next: one canvas switch fewer per frame).
function M.sync(view, lg, cells, keep)
  ensure(view, lg)
  if not view.drawn then
    full(view, lg, cells, keep)
    return false
  end
  partial(view, lg, cells, keep)
  if not view.no_recovery and #plan.diff(view.drawn, cells) > 0 then
    view.stats.recovered = view.stats.recovered + 1
    full(view, lg, cells, keep)
    return true
  end
  return false
end

-- Draws the cached static terrain at (x, y).
function M.draw_static(view, lg, x, y)
  lg.draw(view.canvas, x, y)
end

-- Draws the animated layer (water, foam, glints) for `tick` at (x, y).
-- `warn` (optional, src/render/progress_fx.lua shovel_warning): while
-- `warn.on` the brick look covers the steel enclosure cells.
function M.draw_animated(view, lg, cells, tick, x, y, warn, flash)
  local on = warn ~= nil and warn.on
  local rule = view.profile.fixtures
  local fixture_frame = plan.fixture_frame(rule, tick, flash)
  if
    view.anim_tick ~= tick
    or view.anim_cells ~= view.stats.full + view.stats.partial
    or view.anim_warn ~= on
    or view.anim_fixture_frame ~= fixture_frame
  then
    view.anim:clear()
    local ops = plan.animated_ops(cells, tick, nil, view.profile.variant)
    if rule then
      plan.fixture_ops(ops, view.fixtures, rule.sprite, view.profile.variant, fixture_frame)
    end
    add_ops(view, view.anim, ops)
    if on then
      add_ops(view, view.anim, plan.warning_ops(cells, warn.blocks, nil, view.profile.variant))
    end
    view.anim_tick = tick
    view.anim_cells = view.stats.full + view.stats.partial
    view.anim_warn = on
    view.anim_fixture_frame = fixture_frame
  end
  lg.draw(view.anim, x, y)
end

-- Draws the forest canopy at (x, y).
function M.draw_canopy(view, lg, x, y)
  lg.draw(view.canopy, x, y)
end

return M
