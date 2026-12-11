-- Fixtures for the G5 presentation specs (WP6b): rules-2 stage worlds built
-- through the public sim entry points, a view model as the arena state
-- builds it, and helpers that read what a frame drew through the recording
-- graphics stub (tests/render/gfx_stub.lua). Test-owned fixture state is set
-- on the world after construction (a shield, a power-up, a carrier flag,
-- terrain), exactly as tests/ui/hud_spec.lua does; the presentation under
-- test never writes it.

local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local tuning = require("src.sim.tuning")
local terrain = require("src.sim.terrain")
local presentation = require("src.render.presentation")
local arena_view = require("src.render.arena_view")
local pres = require("config.presentation")

local M = {}

M.FX0, M.FY0 = pres.FIELD_X, pres.FIELD_Y
M.N = 52

-- A rules-2 world of a real stage. opts: players (1), stage (1), rules (2),
-- seed (1).
function M.world(opts)
  opts = opts or {}
  local built = level.load_stage(opts.stage or 1, levels.read_stage)
  local w = sim.new({
    arena = built,
    tuning = tuning.load().values,
    seed = opts.seed or 1,
    players = opts.players or 1,
    rules = opts.rules or 2,
  })
  return w, built
end

-- The view model of one frame ({ world, pres, ... }), as
-- arena_state:view_model builds it. opts: flash, post, built, overlay.
function M.state(w, opts)
  opts = opts or {}
  local flash = opts.flash or "full"
  return {
    world = w,
    pres = presentation.new(w, { seed = 1, flash = flash }),
    counts = { shots = 0, cancels = 0, destroyed = 0 },
    flash = flash,
    debug_strip = false,
    hud_preview = false,
    post = opts.post,
    overlay = opts.overlay,
    title = "STAGE 01",
    stage_name = opts.built and opts.built.name or "TEST",
  }
end

-- Fills the field-pixel rectangle [x0, x1) x [y0, y1) with terrain `code`.
function M.fill(w, x0, y0, x1, y1, code)
  for r = math.floor(y0 / 6), math.floor((y1 - 1) / 6) do
    for c = math.floor(x0 / 6), math.floor((x1 - 1) / 6) do
      w.cells[r * M.N + c + 1] = code
    end
  end
end

-- The tank of `slot` (players) or the first enemy.
function M.player(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- Places a fixture enemy of `archetype` at sim units (x, y) like the
-- spawner's placed tank, without any event; returns it.
function M.enemy(w, archetype, x, y, extra)
  local stage = require("src.sim.stage")
  local id = w.next_tank_id
  w.next_tank_id = id + 1
  local t = stage.new_enemy(w, id, archetype, w.spawner.next, x, y)
  w.spawner.next = w.spawner.next + 1
  for k, v in pairs(extra or {}) do
    t[k] = v
  end
  w.tanks[#w.tanks + 1] = t
  return t
end

-- The sim unit of a canvas-aligned field pixel box (24 px tiles).
function M.u(px)
  return px * 256 / 24
end

-- One frame through the real painter graph. Returns the stub calls of the
-- frame (stub.clear() first).
function M.draw(stub, st)
  stub.clear()
  arena_view.draw(st)
  return stub.calls
end

-- Index of the first call of `calls` that satisfies pred, from `from`.
function M.find(calls, pred, from)
  for i = from or 1, #calls do
    if pred(calls[i], i) then
      return i
    end
  end
end

M.CODE = terrain.CODE

return M
