-- Deterministic enemy AI (G4_PLAN §15.2, decision G4-D2, clarification C1;
-- GAME_DESIGN §4.4, TECHNICAL_DESIGN §5). Pure Lua. A seeded random walk
-- with a target bias; no pathfinding.
--
-- Per enemy tank: ai_dir (the direction it drives), ai_turn (ticks until a
-- voluntary re-pick), ai_fire_in (ticks until the next fire roll),
-- ai_blocked (its last movement made no progress) and ai_fire (the fire
-- request of this tick's spawn phase).
--
-- AI phase, per present enemy in tank order (= spawn order):
--   1. ai_turn - 1; a decision is due when ai_turn <= 0 or ai_blocked (one
--      decision either way; ai_blocked is cleared);
--   2. a decision draws exactly three times, in this order:
--        focus roll      range(1, 1000), always drawn: the nearest present
--                        player when roll <= ai_player_focus and one is
--                        present, else the HQ
--        direction roll  range(1, total) over the weights, picked by
--                        cumulative weight in the order up, right, down, left
--        timer roll      ai_turn = range(ai_turn_min, ai_turn_max)
--   3. ai_fire_in - 1; at 0 a fire roll range(1, 1000), always drawn (also
--      when no bullet slot is free): ai_fire = roll <= fire chance of the
--      archetype; ai_fire_in = ai_decision_period.
-- Weights: ai_bias_target for a direction toward the target along an axis
-- that is not aligned (|d| >= ALIGN between centres), ai_bias_other for the
-- others (>= 1); on a block-triggered decision the blocked direction
-- (the current ai_dir) gets 0, so a blocked enemy never re-picks it.
-- `rng` is anything with range(lo, hi) (the world RNG; a stub in tests).

local units = require("src.sim.units")
local archetypes = require("src.sim.archetypes")

local M = {}

-- Fixed direction order of the weights and the direction roll.
M.DIRS = { "up", "right", "down", "left" }

-- An axis is aligned with the target when the centres differ by less than
-- half a tile (the snap grid). Contract constant.
M.ALIGN = units.SNAP

local HALF = units.TANK / 2

-- Weights of the four directions (M.DIRS order) toward a target centre.
-- `excluded` is the direction that just failed (or nil).
function M.weights(t, tx, ty, excluded, tu)
  local dx = tx - (t.x + HALF)
  local dy = ty - (t.y + HALF)
  local toward = {
    up = dy <= -M.ALIGN,
    right = dx >= M.ALIGN,
    down = dy >= M.ALIGN,
    left = dx <= -M.ALIGN,
  }
  local out = {}
  for i, dir in ipairs(M.DIRS) do
    if dir == excluded then
      out[i] = 0
    elseif toward[dir] then
      out[i] = tu.ai_bias_target
    else
      out[i] = tu.ai_bias_other
    end
  end
  return out
end

-- The direction picked by roll r (1..sum of the weights).
function M.pick(weights, r)
  local acc = 0
  for i, wt in ipairs(weights) do
    acc = acc + wt
    if r <= acc then
      return M.DIRS[i]
    end
  end
  error("ai: roll " .. tostring(r) .. " out of range")
end

local function abs(v)
  return v < 0 and -v or v
end

-- The nearest present player (Manhattan distance between centres; a tie
-- goes to the lower slot), or nil when none is present.
function M.nearest_player(w, t)
  local best, best_d
  for _, p in ipairs(w.tanks) do
    if p.kind == "player" and p.present then
      local d = abs(p.x - t.x) + abs(p.y - t.y)
      if not best or d < best_d or (d == best_d and p.slot < best.slot) then
        best, best_d = p, d
      end
    end
  end
  return best
end

-- The decision target centre for a focus roll: the nearest present player,
-- or the HQ.
function M.target(w, t, focus_roll)
  if focus_roll <= w.tuning.ai_player_focus then
    local p = M.nearest_player(w, t)
    if p then
      return p.x + HALF, p.y + HALF, p
    end
  end
  return w.hq.x + HALF, w.hq.y + HALF, nil
end

-- One tank's AI step (see the header). Returns nothing; mutates t.
function M.decide_tank(w, t, rng)
  local tu = w.tuning
  t.ai_turn = t.ai_turn - 1
  if t.ai_turn <= 0 or t.ai_blocked then
    local excluded = t.ai_blocked and t.ai_dir or nil
    t.ai_blocked = false
    local focus = rng:range(1, 1000)
    local tx, ty = M.target(w, t, focus)
    local wts = M.weights(t, tx, ty, excluded, tu)
    local total = 0
    for _, v in ipairs(wts) do
      total = total + v
    end
    t.ai_dir = M.pick(wts, rng:range(1, total))
    t.ai_turn = rng:range(tu.ai_turn_min, tu.ai_turn_max)
  end
  t.ai_fire_in = t.ai_fire_in - 1
  if t.ai_fire_in <= 0 then
    local roll = rng:range(1, 1000)
    t.ai_fire = roll <= tu.enemy_fire_permille[archetypes.INDEX[t.archetype]]
    t.ai_fire_in = tu.ai_decision_period
  end
end

-- The AI phase: every present enemy in tank order, with the world RNG.
function M.phase(w)
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" and t.present then
      M.decide_tank(w, t, w.rng)
    end
  end
end

-- After movement: blocked = the position did not change and no slide was
-- active at the start of the tick (C1).
function M.after_move(t, x0, y0, was_sliding)
  t.ai_blocked = t.x == x0 and t.y == y0 and not was_sliding
end

return M
