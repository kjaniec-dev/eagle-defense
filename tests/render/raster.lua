-- A CPU rasteriser for the world-canvas draws recorded by
-- tests/render/gfx_stub.lua (R2 fix pass T2, T3). It replays the real
-- layer painters' sprite draws pixel by pixel with the atlas pixels built
-- in memory by tools/lib/artbuild (the same pixels as the committed atlases:
-- art-check proves decoded RGBA equality), honouring the scissor.
--
-- Only what the concealment and occlusion tests need is modelled:
--   * Image + Quad draws: every opaque texel lands, owned by that call.
--   * The canopy canvas draw: owns every pixel of every forest cell (the
--     canopy covers exactly the forest cells; its see-through edge band is
--     the fair edge hint and is ignored, as the C3 classification does).
--   * Other canvases and sprite batches (terrain cache, animated water):
--     ground, owned by nobody (they are below every entity and effect).
-- The result maps each world-canvas pixel to the index of the call that
-- drew it last (owner; 0 = ground) and to its palette index (px; 0 =
-- ground, -1 = canopy).

local M = {}

-- Builds the per-atlas pixel grids once (artbuild output).
function M.atlases(out)
  local by_path = {}
  for name, a in pairs(out.atlases) do
    by_path["assets/sprites/" .. name .. ".png"] = a.grid
  end
  return by_path
end

-- Rasterises calls [from, to] of `stub` that target `canvas`.
-- opts: { w, h, grids (M.atlases), canopy (the canopy canvas), cells,
--         fx0, fy0, skip = function(i, call) -> true to ignore a call }.
-- Returns { owner = {...}, px = {...}, w, h }.
function M.run(stub, canvas, from, to, opts)
  local W, H = opts.w, opts.h
  local owner, px = {}, {}
  for i = 1, W * H do
    owner[i], px[i] = 0, 0
  end
  local function plot(i, x, y, sc, v)
    if x < 0 or y < 0 or x >= W or y >= H then
      return
    end
    if sc and (x < sc[1] or y < sc[2] or x >= sc[1] + sc[3] or y >= sc[2] + sc[4]) then
      return
    end
    owner[y * W + x + 1] = i
    px[y * W + x + 1] = v
  end
  for i = from, to do
    local c = stub.calls[i]
    if c.name == "draw" and c.canvas == canvas and not (opts.skip and opts.skip(i, c)) then
      local obj = c.args[1]
      if obj == opts.canopy then
        local C, N = 6, 52
        for k = 1, N * N do
          if opts.cells[k] == opts.forest_code then
            local cx, cy = ((k - 1) % N) * C, math.floor((k - 1) / N) * C
            for y = 0, C - 1 do
              for x = 0, C - 1 do
                plot(i, opts.fx0 + cx + x, opts.fy0 + cy + y, c.scissor, -1)
              end
            end
          end
        end
      elseif type(obj) == "table" and obj.type == "Image" and c.args[2] then
        local q = c.args[2]
        local g = assert(opts.grids[obj.path], "raster: no grid for " .. tostring(obj.path))
        local x0, y0 = c.args[3], c.args[4]
        for y = 0, q.h - 1 do
          for x = 0, q.w - 1 do
            local v = g.px[(q.y + y) * g.w + q.x + x + 1]
            if v ~= 0 then
              plot(i, x0 + x, y0 + y, c.scissor, v)
            end
          end
        end
      end
    end
  end
  return { owner = owner, px = px, w = W, h = H }
end

-- The opaque pixels (canvas coordinates) of a sprite draw `call`.
function M.pixels(call, grids)
  local q, obj = call.args[2], call.args[1]
  local g = grids[obj.path]
  local list = {}
  for y = 0, q.h - 1 do
    for x = 0, q.w - 1 do
      if g.px[(q.y + y) * g.w + q.x + x + 1] ~= 0 then
        list[#list + 1] = { call.args[3] + x, call.args[4] + y }
      end
    end
  end
  return list
end

-- Renders the world-canvas layers (everything before "post") of arena
-- state-like `st` ({ world, pres }) with the stub installed, and rasterises
-- them. Returns the raster, the call range of every layer (r.marks) and
-- r.again(skip) to rasterise the same calls without some of them.
function M.frame(stub, st, grids)
  local arena_view = require("src.render.arena_view")
  local layout = require("src.render.layout")
  local pres = require("config.presentation")
  local terrain = require("src.sim.terrain")
  stub.clear()
  local d = arena_view.context(st)
  local canvas = arena_view.world_canvas()
  d.lg.setCanvas(canvas)
  local marks = {}
  for _, name in ipairs(layout.LAYERS) do
    if name == "post" then
      break
    end
    local from = #stub.calls + 1
    arena_view.PAINTERS[name](d)
    marks[name] = { from, #stub.calls }
  end
  local run_opts = {
    w = pres.CANVAS_W,
    h = pres.CANVAS_H,
    grids = grids,
    canopy = st.pres.terrain.canopy,
    cells = st.world.cells,
    forest_code = terrain.CODE.forest,
    fx0 = pres.FIELD_X,
    fy0 = pres.FIELD_Y,
  }
  local r = M.run(stub, canvas, 1, #stub.calls, run_opts)
  r.marks = marks
  -- rasterises the same recorded calls again, skipping some:
  -- r.again(function(i, call, marks) -> true to skip)
  function r.again(skip)
    run_opts.skip = function(i, c)
      return skip(i, c, marks)
    end
    local r2 = M.run(stub, canvas, 1, #stub.calls, run_opts)
    run_opts.skip = nil
    return r2
  end
  return r
end

-- True when canvas pixel (x, y) lies on a field cell that is not forest
-- (or outside the field).
function M.open_pixel(cells, x, y)
  local pres = require("config.presentation")
  local terrain = require("src.sim.terrain")
  local fx_, fy_ = x - pres.FIELD_X, y - pres.FIELD_Y
  if fx_ < 0 or fy_ < 0 or fx_ >= 312 or fy_ >= 312 then
    return true
  end
  return cells[math.floor(fy_ / 6) * 52 + math.floor(fx_ / 6) + 1] ~= terrain.CODE.forest
end

-- Pixels that differ between rasters a and b on open (non-forest) ground:
-- { count, first = {x, y} }.
function M.open_diff(a, b, cells)
  local n, first = 0, nil
  for y = 0, a.h - 1 do
    for x = 0, a.w - 1 do
      local i = y * a.w + x + 1
      if a.px[i] ~= b.px[i] and M.open_pixel(cells, x, y) then
        n = n + 1
        first = first or { x, y }
      end
    end
  end
  return { count = n, first = first }
end

return M
