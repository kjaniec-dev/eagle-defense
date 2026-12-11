-- luacheck: std luajit+love, globals love
-- Synthetic rules-2 scenes for the art review (G5_PLAN §8.7), drawn through
-- the REAL presentation: the arena state's view model into
-- src/render/arena_view.lua, onto a real 640 x 360 screen canvas
-- (src/render/screen.lua) exactly as the app does. A scene is a fresh arena
-- state of a real campaign stage whose world is then arranged between
-- ticks the way the specs arrange worlds (tests/render/g5_helpers.lua):
-- terrain codes, tank positions, the shield and carrier flags, the Clock and
-- Shovel counters and the power-up are set, and the Shovel goes through its
-- public sim function. The simulation is never stepped, so a scene is a
-- frozen frame at the sim tick it names; the presentation under review only
-- reads the world.
--
-- Pixels are exact: the canvas is read back (ImageData) and cropped, so a
-- panel shows what the game draws and nothing else. Sandbox evidence only.

local arena_state = require("src.app.states.arena")
local screen_mod = require("src.render.screen")
local arena_view = require("src.render.arena_view")
local powerups = require("src.sim.powerups")
local shovel = require("src.sim.shovel")
local terrain = require("src.sim.terrain")
local stage_mod = require("src.sim.stage")
local layout = require("src.render.layout")
local pres = require("config.presentation")
local rootfs = require("tools.art_review_sheet.rootfs")

local M = {}

M.N = 52
M.CELL = 6
M.TILE = pres.TILE_PX
M.FX0, M.FY0 = pres.FIELD_X, pres.FIELD_Y
M.CODE = terrain.CODE
M.FLASH_MODES = { "full", "reduced", "off" }

local screen

-- A 640 x 360 ImageData of the frame the state draws now (post effects as
-- the state's settings say).
function M.capture(st)
  screen = screen or screen_mod.new()
  screen:begin()
  st:draw()
  screen:finish()
  return screen.canvas:newImageData()
end

-- A fresh arena state (rules `opts.rules`, default 2; `opts.debug_hud` shows
-- the status strip) of campaign stage `opts.stage` (1), with
-- `opts.players` (1) players, flash mode `opts.flash` (full) and the post
-- stack `opts.lit` (off: palette-pure world canvas; on: lights and bloom as
-- the app's default).
function M.state(opts)
  opts = opts or {}
  local ctx = {
    stage = opts.stage or 1,
    players = opts.players or 1,
    rules = opts.rules or 2,
    flash = opts.flash or "full",
    debug_hud = opts.debug_hud == true,
    post = { lights = opts.lit == true, bloom = opts.lit == true },
    read_stage = function(id)
      return assert(rootfs.read(("levels/%02d.lua"):format(id)))
    end,
    quit = function() end,
    clock = os.clock,
  }
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

-- Field pixel -> sim units of a 24 px aligned tank box at that pixel.
function M.u(px)
  return math.ceil(px * 256 / M.TILE)
end

-- Empties every cell: a plain asphalt field (the HQ decor stays).
function M.clear(w)
  for i = 1, #w.cells do
    w.cells[i] = M.CODE.empty
  end
end

-- Fills the field-pixel rectangle [x0, x1) x [y0, y1) with terrain `code`.
function M.fill(w, x0, y0, x1, y1, code)
  for r = math.floor(y0 / M.CELL), math.floor((y1 - 1) / M.CELL) do
    for c = math.floor(x0 / M.CELL), math.floor((x1 - 1) / M.CELL) do
      w.cells[r * M.N + c + 1] = code
    end
  end
end

function M.player(w, slot)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.slot == slot then
      return t
    end
  end
end

-- Moves a tank to the field pixel (px, py) (top-left of its 24 px box).
function M.place(t, px, py)
  t.x, t.y = M.u(px), M.u(py)
end

-- Removes every tank except the listed ones from view (not present: the
-- layout skips them).
function M.only(w, keep)
  local k = {}
  for _, t in ipairs(keep) do
    k[t] = true
  end
  for _, t in ipairs(w.tanks) do
    if not k[t] then
      t.present = false
    end
  end
end

-- A fixture enemy of `archetype` at field pixel (px, py), like the spawner's
-- placed tank. `extra` fields are set on it (carrier = true ...).
function M.enemy(w, archetype, px, py, extra)
  local id = w.next_tank_id
  w.next_tank_id = id + 1
  local t = stage_mod.new_enemy(w, id, archetype, w.spawner.next, M.u(px), M.u(py))
  w.spawner.next = w.spawner.next + 1
  for k, v in pairs(extra or {}) do
    t[k] = v
  end
  w.tanks[#w.tanks + 1] = t
  return t
end

-- The shovel through its public sim function (blocks become steel, or wait
-- while a tank stands on them); `left` is set to the given value afterwards.
function M.fortify(w, left)
  shovel.fortify(w, function() end)
  w.prog.shovel.left = left or w.tuning.shovel_ticks
end

-- The 24 px power-up tile at field pixel (px, py).
function M.powerup(w, kind, px, py)
  powerups.place(w, kind, M.u(px), M.u(py))
end

M.px = layout.px

-- Releases the cached GL resources of the previous scene's frame (the arena
-- view keeps the last presentation's canvases).
function M.release()
  collectgarbage()
end

M.arena_view = arena_view

return M
