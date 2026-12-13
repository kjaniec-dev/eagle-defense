-- Diagnostic bots (G7_CAMPAIGN §F.3). Generic instruments, identical for
-- every stage and never tuned per stage. Pure and deterministic: they read
-- the world and never mutate it.
--
--   HUNT   the app's stage bot with power-up collection
--   GUARD  hunts like HUNT; while an enemy threatens the HQ (within
--          THREAT_RANGE of it, or in line with the enclosure) it shoots the
--          threat only along a line that does not cross the HQ, and
--          otherwise holds its own spawn post
--   PAIR   2P: slot 1 HUNT, slot 2 GUARD

local stage_bot = require("src.app.stage_bot")
local level = require("src.sim.level")
local units = require("src.sim.units")

local M = {}

local T = units.TANK
local HALF = math.floor(T / 2)
local H = units.SNAP -- one half-tile

M.THREAT_RANGE = 6 * H
-- Turning is also a driving step, so the post has hysteresis: it is reached
-- within POST_REACH and left only beyond POST_SLACK.
M.POST_REACH = math.floor(H / 2)
M.POST_SLACK = 2 * H
M.DETOUR_TICKS = 24
M.SHOT_HALF_WIDTH = math.floor(H / 2)

M.GUARDS = { HUNT = {}, GUARD = { [1] = true, [2] = true }, PAIR = { [2] = true } }

-- The enclosure's bounding box in units.
local EX0, EY0, EX1, EY1 = math.huge, math.huge, 0, 0
for _, p in ipairs(level.HQ_ENCLOSURE) do
  EX0, EY0 = math.min(EX0, p[1] * H), math.min(EY0, p[2] * H)
  EX1, EY1 = math.max(EX1, (p[1] + 1) * H), math.max(EY1, (p[2] + 1) * H)
end

-- Chebyshev gap between a tank box at (x, y) and the HQ box.
function M.hq_gap(w, x, y)
  local gx = math.max(0, w.hq.x - (x + T), x - (w.hq.x + T))
  local gy = math.max(0, w.hq.y - (y + T), y - (w.hq.y + T))
  return math.max(gx, gy)
end

local function threatens(w, e)
  local cx, cy = e.x + HALF, e.y + HALF
  return M.hq_gap(w, e.x, e.y) <= M.THREAT_RANGE
    or (cx >= EX0 and cx <= EX1)
    or (cy >= EY0 and cy <= EY1)
end

-- The threatening enemy nearest the HQ (ties: the lower id), or nil.
local function threat_of(w)
  local best, bd
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present and threatens(w, t) then
      local d = math.abs(t.x - w.hq.x) + math.abs(t.y - w.hq.y)
      if not bd or d < bd then
        best, bd = t, d
      end
    end
  end
  return best
end

-- Whether a shot from `me` in direction `dir`, travelling `reach` units,
-- stays clear of the HQ enclosure.
local function lane_safe(me, dir, reach)
  local cx, cy = me.x + HALF, me.y + HALF
  local s = M.SHOT_HALF_WIDTH
  local x0, y0, x1, y1 = cx - s, cy - s, cx + s, cy + s
  if dir == "up" then
    y0 = cy - reach
  elseif dir == "down" then
    y1 = cy + reach
  elseif dir == "left" then
    x0 = cx - reach
  else
    x1 = cx + reach
  end
  return not (x0 < EX1 and x1 > EX0 and y0 < EY1 and y1 > EY0)
end

local function busy(w, id)
  for _, b in ipairs(w.bullets) do
    if b.alive and b.owner == id then
      return true
    end
  end
  return false
end

-- `last` is the movement record of the previous tick.
local function guard_input(self, w, me, threat, last)
  local slot = me.slot
  local dx, dy = threat.x - me.x, threat.y - me.y
  local aim, reach
  if math.abs(dx) < stage_bot.ALIGN then
    aim, reach = dy < 0 and "up" or "down", math.abs(dy)
  elseif math.abs(dy) < stage_bot.ALIGN then
    aim, reach = dx < 0 and "left" or "right", math.abs(dx)
  end
  if aim and lane_safe(me, aim, reach) then
    if me.facing ~= aim then
      return { dir = aim }
    end
    return { press = not busy(w, me.id) }
  end

  local px, py = me.spawn_x - me.x, me.spawn_y - me.y
  local slack = self.holding[slot] and M.POST_SLACK or M.POST_REACH
  self.holding[slot] = math.abs(px) < slack and math.abs(py) < slack
  if self.holding[slot] then
    -- at the post: fire up the own lane
    if me.facing ~= "up" then
      return { dir = "up" }
    end
    return { press = not busy(w, me.id) }
  end
  local det = self.detour[slot]
  local blocked = last and last.moved and last.x == me.x and last.y == me.y
  if det then
    det.left = det.left - 1
    if det.left > 0 and not blocked then
      return { dir = det.dir }
    end
    self.detour[slot] = nil
  end
  local hdir, vdir = px < 0 and "left" or "right", py < 0 and "up" or "down"
  local primary, secondary = hdir, vdir
  if math.abs(py) > math.abs(px) then
    primary, secondary = vdir, hdir
  end
  if blocked then
    local alt = last.dir == primary and secondary or primary
    if alt == last.dir then
      alt = (alt == "left" or alt == "right") and "up" or "left"
    end
    self.detour[slot] = { dir = alt, left = M.DETOUR_TICKS }
    return { dir = alt }
  end
  return { dir = primary }
end

local function frame(self, w)
  local before = { self.bot.last[1], self.bot.last[2] }
  local out = stage_bot.frame(self.bot, w)
  local threat = next(self.guard) and threat_of(w)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.present and self.guard[t.slot] then
      if threat then
        local spec = guard_input(self, w, t, threat, before[t.slot])
        out[t.slot] =
          { dir = spec.dir, fire = spec.press == true, fire_pressed = spec.press == true }
        -- the shared movement record, so blocked moves are seen next tick
        self.bot.last[t.slot] = { x = t.x, y = t.y, dir = spec.dir, moved = spec.dir ~= nil }
        self.bot.detour[t.slot] = nil
      else
        self.detour[t.slot], self.holding[t.slot] = nil, nil
      end
    end
  end
  return out
end

-- A new bot of the given name; `bot:frame(w)` returns the next InputFrame.
function M.new(name)
  local guard = assert(M.GUARDS[name], "diag_bots: unknown bot " .. tostring(name))
  return {
    bot = stage_bot.new({ collect = true }),
    guard = guard,
    detour = {},
    holding = {},
    frame = frame,
  }
end

return M
