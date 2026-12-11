-- A deterministic player script for stages (G4_PLAN §15.7, §15.8): drives
-- the players of a campaign world from its state alone, with no RNG, clock
-- or presentation input. Used by the benchmark workload (perf.stage_frame),
-- the G4 golden-replay generator and liveness checks. It never mutates the
-- world. Pure Lua (no love), so tools and tests can require it.
--
-- Per present player, in this order:
--   0. (only with `collect`, M.new{ collect = true }, rules 2) the
--      uncollected power-up in line of sight (centres within ALIGN on one
--      axis, no tank-blocking terrain on the straight corridor between):
--      drive straight at it, firing while the player has no active bullet.
--      With no enemy in the line of fire (step 1), the power-up also
--      replaces the target enemy of step 2, so the player lines up with it.
--      Off by default, so the G4 benchmark and every recorded golden input
--      (generated with the bot) are unchanged;
--   1. an enemy in the line of fire (centres within ALIGN on one axis):
--      face it, then press fire while the player has no active bullet;
--   2. else move toward the target enemy (the one nearest the HQ, ties to
--      the lower id) to line up with it, preferring the axis with the larger
--      offset; on a blocked move try the other axis, then a detour;
--   3. no enemy: return toward the player's guard post.

local units = require("src.sim.units")
local terrain = require("src.sim.terrain")

local M = {}

M.ALIGN = 96
-- Ticks without moving toward a power-up in sight (a tank in the way, a
-- brick not yet shot away) before the bot detours.
M.STALL_TICKS = 90

local T = units.TANK
local HALF = math.floor(T / 2)
local PERP = { up = "left", down = "right", left = "down", right = "up" }

local function centre(t)
  return t.x + HALF, t.y + HALF
end

local function bullets_of(w, id)
  for _, b in ipairs(w.bullets) do
    if b.alive and b.owner == id then
      return true
    end
  end
  return false
end

local function in_line(me, e)
  local mx, my = centre(me)
  local ex, ey = centre(e)
  local dx, dy = ex - mx, ey - my
  if math.abs(dx) < M.ALIGN then
    return dy < 0 and "up" or "down", math.abs(dy)
  end
  if math.abs(dy) < M.ALIGN then
    return dx < 0 and "left" or "right", math.abs(dx)
  end
end

-- New per-run state: the previous positions (block detection) and detours.
-- opts.collect: also collect power-ups in line of sight (rules 2).
function M.new(opts)
  return { last = {}, detour = {}, stall = {}, collect = opts ~= nil and opts.collect == true }
end

-- Cells a tank cannot cross and a bullet cannot remove (brick excluded).
local WALL = {}
for code = 0, terrain.COUNT - 1 do
  WALL[code + 1] = terrain.BLOCKS_TANKS[code + 1] and terrain.DESTROY[code + 1] ~= "brick"
end

-- The direction of the uncollected power-up when it is in line of sight of
-- player tank `me`, else nil. The corridor is the tank box swept along the
-- axis from the tank to the item; any cell in it that blocks tanks and
-- cannot be shot away (steel, water, block) breaks the line. Brick does not:
-- the player fires at it on the way.
local function powerup_dir(w, me)
  local pu = w.prog and w.prog.powerup
  if not pu then
    return nil
  end
  local dx, dy = pu.x - me.x, pu.y - me.y
  if math.abs(dx) < M.ALIGN and math.abs(dy) < M.ALIGN then
    return nil -- already on it: the pickup phase takes it
  end
  local x, y, wd, ht, dir
  if math.abs(dx) < M.ALIGN then
    dir = dy < 0 and "up" or "down"
    x, y, wd, ht = me.x, math.min(me.y, pu.y), T, math.abs(dy) + T
  elseif math.abs(dy) < M.ALIGN then
    dir = dx < 0 and "left" or "right"
    x, y, wd, ht = math.min(me.x, pu.x), me.y, math.abs(dx) + T, T
  else
    return nil
  end
  if terrain.box_hits(w.cells, x, y, wd, ht, WALL) then
    return nil
  end
  return dir
end

local function target_enemy(w)
  local hx, hy = w.hq.x + HALF, w.hq.y + HALF
  local best, bd
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present then
      local cx, cy = centre(t)
      local d = math.abs(cx - hx) + math.abs(cy - hy)
      if not bd or d < bd then
        best, bd = t, d
      end
    end
  end
  return best
end

local function player_input(state, w, me)
  local key = me.slot
  -- 0. a power-up in sight (rules 2 workload only); firing at bricks on the way; a long stall or a
  -- running detour hands over to the normal logic below
  if state.collect and not state.detour[key] then
    local d = powerup_dir(w, me)
    if d then
      local last = state.last[key]
      local still = last and last.x == me.x and last.y == me.y
      state.stall[key] = still and (state.stall[key] or 0) + 1 or 0
      if state.stall[key] < M.STALL_TICKS then
        if me.facing ~= d then
          return { dir = d }
        end
        return { dir = d, press = not bullets_of(w, me.id) }
      end
      state.stall[key] = 0 -- no progress for long: the normal logic detours
    end
  end
  -- 1. shoot what is in line (nearest first)
  local shoot_dir, sd
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present then
      local d, dist = in_line(me, t)
      if d and (not sd or dist < sd) then
        shoot_dir, sd = d, dist
      end
    end
  end
  if shoot_dir then
    state.detour[key] = nil
    if me.facing ~= shoot_dir then
      return { dir = shoot_dir }
    end
    return { press = not bullets_of(w, me.id) }
  end
  -- 2. move to line up with the target
  local last = state.last[key]
  local blocked = last and last.x == me.x and last.y == me.y and last.moved
  local det = state.detour[key]
  if det then
    det.left = det.left - 1
    if det.left <= 0 or blocked then
      state.detour[key] = nil
    else
      return { dir = det.dir }
    end
  end
  local e = target_enemy(w)
  local tx, ty
  local pu = state.collect and w.prog and w.prog.powerup
  if pu then
    -- (rules 2 workload) line up with the uncollected power-up
    e = { x = pu.x, y = pu.y }
    tx, ty = pu.x + HALF, pu.y + HALF
  elseif e then
    tx, ty = centre(e)
  else
    tx, ty = me.spawn_x + HALF, me.spawn_y - 2 * T + HALF
  end
  local mx, my = centre(me)
  local dx, dy = tx - mx, ty - my
  local hdir = dx < 0 and "left" or "right"
  local vdir = dy < 0 and "up" or "down"
  local primary, secondary = hdir, vdir
  if math.abs(dy) > math.abs(dx) then
    primary, secondary = vdir, hdir
  end
  if not e and math.abs(dx) < 16 and math.abs(dy) < 16 then
    return { press = false }
  end
  if blocked then
    local tried = last.dir
    local alt = tried == primary and secondary or primary
    if alt == tried then
      alt = PERP[tried]
    end
    state.detour[key] = { dir = alt, left = 24 }
    return { dir = alt }
  end
  return { dir = primary, press = false }
end

-- The InputFrame for the next tick of campaign world w; records what it
-- asked for, so the next call can detect a blocked move.
function M.frame(state, w)
  local frame = {}
  for slot = 1, 2 do
    frame[slot] = { dir = nil, fire = false, fire_pressed = false }
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" then
      if t.present then
        local spec = player_input(state, w, t)
        frame[t.slot] =
          { dir = spec.dir, fire = spec.press == true, fire_pressed = spec.press == true }
        state.last[t.slot] = { x = t.x, y = t.y, dir = spec.dir, moved = spec.dir ~= nil }
      else
        state.last[t.slot] = nil
        state.detour[t.slot] = nil
      end
    end
  end
  return frame
end

return M
