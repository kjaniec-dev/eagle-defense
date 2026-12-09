-- Presentation animation state (G3 plan §7.1, §7.3): per-tank track phase.
-- Pure Lua: no `love`, no requires (tests/render/anim_spec.lua checks it
-- with tools/lib/boundaries). It reads the world and never writes it; the
-- state is a derived renderer cache that lives only in presentation state,
-- never on the world table (C8).
--
-- Clock: the sim tick only. `update` is called once per simulated tick,
-- after sim.step (src/app/states/arena.lua), and `track_frame` is a pure
-- read, so the frame drawn depends only on the sequence of world states,
-- never on the wall clock or on how many frames were rendered.
--
-- Track phase = forward travel. Each tick, the tank's displacement along
-- its facing axis is added to its travel (in sim units). The perpendicular
-- turn snap is not forward movement (G2 clarification C6) and is ignored.
-- TRACK_STEPS_PER_TILE track frames per tile of travel: 24, i.e. exactly
-- one frame per pixel at the approved 24 px tiles. The tread pattern of
-- the R1 sprites shifts one pixel per frame (tools/lib/spritec.lua), so
-- the visible top run of the track moves with the ground speed.
--   * A tank blocked at contact does not move, so its tracks hold.
--   * Ice skid: a tick on which the tank's slide state (t.slide_dir, read
--     only) was set before or after the step is a skid tick; the track
--     frame holds while the position changes. The one ambiguous case, a
--     slide cancelled by an input move on the same tick, holds the frame
--     for that single tick.
--   * Respawn: a tank that is not present loses its entry; when it comes
--     back it starts at phase 0 at its new position. Any other per-tick
--     jump longer than JUMP_U (a teleport) moves the baseline without
--     advancing the phase.

local M = {}

M.TILE_U = 256 -- src/sim/units.TILE (render reads sim state, never mutates it)
M.TRACK_STEPS_PER_TILE = 24
-- Longer than any legal one-tick move: player_speed plus a turn snap of at
-- most 64 u stays far below half a tile.
M.JUMP_U = 128

local function abs(v)
  return v < 0 and -v or v
end

function M.new()
  return { tanks = {} }
end

-- Advances the animation state by one sim tick from the (read-only) world.
-- The first call after M.new only records the baselines. Entries of tanks
-- that left the list (destroyed G4 enemies) are dropped, so the state
-- stays bounded over a stage. Ordered iteration only: `state.order` holds
-- the ids of the previous tick's list, and both it and the world's list
-- are in ascending id order (world invariant), so one merge walk finds the
-- ids that left.
function M.update(state, world)
  local entries = state.tanks
  local tanks = world.tanks
  local order = state.order or {}
  state.order = order
  local j = 1
  for i = 1, #order do
    local id = order[i]
    while tanks[j] and tanks[j].id < id do
      j = j + 1
    end
    if not (tanks[j] and tanks[j].id == id) then
      entries[id] = nil
    end
  end
  local n = #tanks
  for i = 1, n do
    order[i] = tanks[i].id
  end
  for i = #order, n + 1, -1 do
    order[i] = nil
  end
  for _, t in ipairs(world.tanks) do
    local a = entries[t.id]
    if not t.present then
      entries[t.id] = nil
    elseif not a then
      entries[t.id] = { x = t.x, y = t.y, travel = 0, sliding = t.slide_dir ~= nil }
    else
      local dx, dy = t.x - a.x, t.y - a.y
      local skid = a.sliding or t.slide_dir ~= nil
      if abs(dx) + abs(dy) <= M.JUMP_U and not skid then
        local horizontal = t.facing == "left" or t.facing == "right"
        a.travel = a.travel + (horizontal and abs(dx) or abs(dy))
      end
      a.x, a.y = t.x, t.y
      a.sliding = t.slide_dir ~= nil
    end
  end
end

-- Track frame (1..frames) of tank `id`. Frame 1 for unknown tanks and for
-- single-frame sprites.
function M.track_frame(state, id, frames)
  local a = state and state.tanks[id]
  if not a or frames <= 1 then
    return 1
  end
  local step = math.floor(a.travel * M.TRACK_STEPS_PER_TILE / M.TILE_U)
  return step % frames + 1
end

return M
