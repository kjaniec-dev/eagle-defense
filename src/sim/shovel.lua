-- The Shovel (G5_PLAN §5.6; rules 2 only, reached through progress.lua).
-- Pure Lua, integers, no RNG.
--
-- w.prog.shovel = { left, blocks = { [1..8] = state } } with one state per
-- HQ-enclosure block (hq.ENCLOSURE, list order):
--
--   idle        no shovel operation; the cells are whatever the fight left
--   steel       fortified: the four cells are steel (or shot open by a
--               star-3 player; the block stays `steel`)
--   wait_steel  fortify blocked by a tank standing on the block
--   wait_brick  expiry blocked by a tank standing on the block
--
-- The state IS the pending operation: there is no queue and no per-block
-- timer, and every transition overwrites the previous state (§5.6.2, so no
-- stale operation can survive a refresh or an expiry). A block converts
-- only as a whole (its four cells, ascending) and only while no present
-- tank of either faction overlaps its 128 x 128 u box (integer test,
-- touching does not count). Every cell change is reported by one
-- `terrain_changed { cause, to, cells }` event listing only the cells that
-- changed (1-based row-major cell indices, ascending); a conversion that
-- changes nothing emits nothing. This module is the only writer of the
-- enclosure cells outside destruction.
--
-- Tick placement (G5_PLAN §5.1, §5.6.6): `fortify` runs in phase 1, before
-- the bullet phase; `upkeep` in phase 6.4, after it.

local units = require("src.sim.units")
local geom = require("src.sim.geom")
local terrain = require("src.sim.terrain")
local hq = require("src.sim.hq")

local M = {}

local T = units.TANK
local SNAP, CELLS_PER_ROW = units.SNAP, units.CELLS
local BLOCK_CELLS = math.floor(SNAP / units.CELL)
local STEEL, BRICK = terrain.CODE.steel, terrain.CODE.brick

M.BLOCK_COUNT = #hq.ENCLOSURE

-- Per block: the box (x, y) in u and the four cell indices, ascending.
local BLOCKS = {}
for i, b in ipairs(hq.ENCLOSURE) do
  local cells = {}
  for dr = 0, BLOCK_CELLS - 1 do
    for dc = 0, BLOCK_CELLS - 1 do
      cells[#cells + 1] = (b[2] * BLOCK_CELLS + dr) * CELLS_PER_ROW + b[1] * BLOCK_CELLS + dc + 1
    end
  end
  BLOCKS[i] = { x = b[1] * SNAP, y = b[2] * SNAP, cells = cells }
end

-- The box and cells of block i (read-only; for tests and presentation).
function M.block(i)
  local b = BLOCKS[i]
  return b.x, b.y, b.cells
end

-- True when any present tank overlaps block i (the integer box test).
function M.occupied(w, i)
  local b = BLOCKS[i]
  for _, t in ipairs(w.tanks) do
    if t.present and geom.overlaps(t.x, t.y, T, T, b.x, b.y, SNAP, SNAP) then
      return true
    end
  end
  return false
end

-- Sets the four cells of block i to `code`; returns the indices that
-- actually changed, ascending.
local function convert(w, i, code)
  local changed = {}
  for _, c in ipairs(BLOCKS[i].cells) do
    if w.cells[c] ~= code then
      w.cells[c] = code
      changed[#changed + 1] = c
    end
  end
  return changed
end

local function announce(w, emit, cause, to, cells)
  if #cells > 0 then
    emit(w, { type = "terrain_changed", cause = cause, to = to, cells = cells })
  end
end

-- Phase 1, every Shovel pickup (§5.6.3): total and idempotent. Every block
-- becomes steel unless a tank stands on it (then `wait_steel`, cells
-- untouched), whatever it held and whatever state it was in; `left`
-- refreshes to shovel_ticks (never adds), which also re-arms the warning.
function M.fortify(w, emit)
  local sh = w.prog.shovel
  sh.left = w.tuning.shovel_ticks
  for i = 1, M.BLOCK_COUNT do
    if M.occupied(w, i) then
      sh.blocks[i] = "wait_steel"
    else
      sh.blocks[i] = "steel"
      announce(w, emit, "shovel", "steel", convert(w, i, STEEL))
    end
  end
end

-- The `left` value at which the warning is emitted (§5.6.9): the tuned
-- shovel_warning_ticks, capped at shovel_ticks - 1 so that a warning tuned
-- as long as the whole effect still fires once, in the first tick. 0 means
-- no warning.
local function warning_at(tu)
  local at = tu.shovel_warning_ticks
  if at >= tu.shovel_ticks then
    at = tu.shovel_ticks - 1
  end
  return at
end

-- Expiry (`left` just reached 0), blocks in list order (§5.6.2, §5.6.4):
-- a `steel` or `wait_steel` block that is free becomes fresh brick and
-- `idle`; an occupied one waits (`wait_brick`). Returns the set of blocks
-- handled, so the retries skip them.
local function expire(w, emit)
  local sh = w.prog.shovel
  local handled = {}
  for i = 1, M.BLOCK_COUNT do
    if sh.blocks[i] ~= "idle" then
      handled[i] = true
      if M.occupied(w, i) then
        sh.blocks[i] = "wait_brick"
      else
        sh.blocks[i] = "idle"
        announce(w, emit, "shovel_end", "brick", convert(w, i, BRICK))
      end
    end
  end
  emit(w, { type = "effect_expired", effect = "shovel" })
  return handled
end

-- Phase 6.4 (§5.6.4), after the Clock: the decrement, then in this order
-- (1) the expiry when `left` just reached 0, (2) the retries in list order
-- for blocks not handled by the expiry: `wait_brick` while free -> fresh
-- brick and `idle`; `wait_steel` while free and the shovel is still active
-- -> `steel`. `shovel_warning { left }` is emitted once, when `left`
-- becomes the warning value.
function M.upkeep(w, emit)
  local sh = w.prog.shovel
  local handled = {}
  if sh.left > 0 then
    sh.left = sh.left - 1
    if sh.left == 0 then
      handled = expire(w, emit)
    else
      local at = warning_at(w.tuning)
      if at > 0 and sh.left == at then
        emit(w, { type = "shovel_warning", left = sh.left })
      end
    end
  end
  for i = 1, M.BLOCK_COUNT do
    local s = sh.blocks[i]
    if not handled[i] and (s == "wait_brick" or (s == "wait_steel" and sh.left > 0)) then
      if not M.occupied(w, i) then
        if s == "wait_brick" then
          sh.blocks[i] = "idle"
          announce(w, emit, "shovel_end", "brick", convert(w, i, BRICK))
        else
          sh.blocks[i] = "steel"
          announce(w, emit, "shovel", "steel", convert(w, i, STEEL))
        end
      end
    end
  end
end

return M
