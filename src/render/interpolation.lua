-- Optional view-only tank motion. A swept box must remain fully visible
-- before any attached shadow, shield or light receives a blended position.
local conceal = require("src.render.conceal")
local layout = require("src.render.layout")
local units = require("src.sim.units")
local M = {}

function M.new()
  return { previous = {}, current = {}, spare = {} }
end

local function capture(cache, spare, board, tile_px, discontinuity)
  for _, tank in ipairs(board.tanks) do
    if tank.present then
      local entry = table.remove(spare) or {}
      local x = layout.px(tank.x, tile_px)
      local y = layout.px(tank.y, tile_px)
      entry.x, entry.y, entry.facing = tank.x, tank.y, tank.facing
      entry.visible = conceal.classify(board.cells, x, y, tile_px, tile_px) == "visible"
      entry.continuous = not (discontinuity and discontinuity[tank.id])
      cache[tank.id] = entry
    end
  end
end

function M.capture(state, board, events, tile_px)
  local recycle = state.previous
  state.previous, state.current = state.current, recycle
  for id, entry in pairs(recycle) do
    state.spare[#state.spare + 1] = entry
    recycle[id] = nil
  end
  local reset
  for _, event in ipairs(events or {}) do
    if
      event.type == "tank_spawn"
      or event.type == "tank_respawn"
      or event.type == "tank_destroyed"
    then
      reset = reset or {}
      reset[event.tank or event.id] = true
    end
  end
  capture(state.current, state.spare, board, tile_px, reset)
  state.limit = board.tuning.player_speed
  for _, speed in ipairs(board.tuning.enemy_speed) do
    state.limit = math.max(state.limit, speed)
  end
end

function M.place(state, tanks, cells, alpha, tile_px, ox, oy)
  for _, tank in ipairs(tanks) do
    local prev, cur = state.previous[tank.id], state.current[tank.id]
    if
      prev
      and cur
      and cur.continuous
      and prev.visible
      and cur.visible
      and prev.facing == cur.facing
    then
      local dx, dy = cur.x - prev.x, cur.y - prev.y
      if math.abs(dx) + math.abs(dy) <= state.limit and (dx ~= 0 or dy ~= 0) then
        local x0, y0 = layout.px(prev.x, tile_px), layout.px(prev.y, tile_px)
        local x1, y1 = layout.px(cur.x, tile_px), layout.px(cur.y, tile_px)
        local left, top = math.min(x0, x1) - 2, math.min(y0, y1) - 2
        local w, h = math.abs(x1 - x0) + tile_px + 4, math.abs(y1 - y0) + tile_px + 4
        if conceal.classify(cells, left, top, w, h) == "visible" then
          local pixels = tile_px / units.TILE
          tank.x = ox + math.floor((prev.x + dx * alpha) * pixels)
          tank.y = oy + math.floor((prev.y + dy * alpha) * pixels)
        end
      end
    end
  end
end

return M
