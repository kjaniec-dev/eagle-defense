-- The projectile occlusion rule (ART_DIRECTION §2.4; G3_PLAN §18.13 T3):
-- a projectile that exists in the simulation and is not legitimately
-- concealed by the forest is never fully obscured by effects for more than
-- MAX_HIDDEN_TICKS consecutive presentation ticks. Pure Lua, independent of
-- how the frame was produced, so the shader-off tests (tests/render/
-- occlusion_spec.lua) and the R3 shader-on tests share one definition.
--
-- A projectile is "considered" on a tick when at least one pixel of its
-- sprite lies on open ground (not a forest cell); it is "obscured" when none
-- of those open pixels shows the projectile.

local M = {}

M.MAX_HIDDEN_TICKS = 2

-- Counts the sprite pixels that show the projectile. `pixels` is a list of
-- { x, y }; `shows(x, y)` is true where the frame shows the projectile at
-- that pixel; `open(x, y)` is true on open ground. Returns shown, open.
function M.count(pixels, shows, open)
  local shown, considered = 0, 0
  for _, p in ipairs(pixels) do
    if open(p[1], p[2]) then
      considered = considered + 1
      if shows(p[1], p[2]) then
        shown = shown + 1
      end
    end
  end
  return shown, considered
end

-- A streak tracker over ticks: observe(id, tick, state) with state
-- "obscured", "shown" or "excluded" (concealed or absent: the streak ends).
function M.tracker()
  local tr = { streak = {}, last = {}, max = 0, worst = nil, obscured = 0, observed = 0 }
  function tr.observe(id, tick, state)
    tr.observed = tr.observed + 1
    if state == "obscured" then
      tr.obscured = tr.obscured + 1
      local s = (tr.last[id] == tick - 1 and tr.streak[id] or 0) + 1
      tr.streak[id] = s
      tr.last[id] = tick
      if s > tr.max then
        tr.max, tr.worst = s, { id = id, tick = tick }
      end
    else
      tr.streak[id], tr.last[id] = 0, nil
    end
  end
  function tr.ok()
    return tr.max <= M.MAX_HIDDEN_TICKS
  end
  return tr
end

return M
