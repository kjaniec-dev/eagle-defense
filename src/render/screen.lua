-- Owns the fixed-resolution game canvas and presents it to the window.
-- The placement math lives in render/viewport.lua, which is pure and
-- tested; this file is the LÖVE adapter.

local viewport = require("src.render.viewport")

local M = {}

local Screen = {}
Screen.__index = Screen

function M.new(w, h)
  local self = setmetatable({}, Screen)
  self.w, self.h = w or viewport.CANVAS_W, h or viewport.CANVAS_H
  -- Internal pixel-art resources use an explicit pixel density of 1 texel
  -- per internal pixel. LÖVE 11 would otherwise default to the display DPI
  -- (a 1280x720-texel canvas on Retina). See TECHNICAL_DESIGN §2.
  self.canvas = love.graphics.newCanvas(self.w, self.h, { dpiscale = 1 })
  self.canvas:setFilter("nearest", "nearest")
  self.mode = "integer"
  self.prescaled = nil -- intermediate canvas for "fit" mode
  self.vp = nil
  return self
end

function Screen:begin()
  love.graphics.setCanvas(self.canvas)
  love.graphics.clear(0, 0, 0, 1)
end

function Screen:finish()
  love.graphics.setCanvas()
end

-- The CRT shader for the next presents, or nil (src/render/shaders/crt).
function Screen:set_crt(shader)
  self.crt = shader
end

function Screen:cycle_mode()
  self.mode = viewport.next_mode(self.mode)
end

local function ensure_prescaled(self, k)
  local c = self.prescaled
  if c and c:getWidth() == self.w * k then
    return c
  end
  c = love.graphics.newCanvas(self.w * k, self.h * k, { dpiscale = 1 })
  c:setFilter("linear", "linear")
  self.prescaled = c
  return c
end

-- Draws the canvas into the window. It must be called with no canvas active.
function Screen:present()
  local pw, ph = love.graphics.getPixelDimensions()
  local dpi = love.graphics.getDPIScale()
  local vp = viewport.compute(pw, ph, self.w, self.h, self.mode)
  self.vp = vp

  love.graphics.clear(0, 0, 0, 1)
  love.graphics.setColor(1, 1, 1, 1)
  self.crt_executed = false
  if self.mode == "integer" then
    local lx, ly, ls = viewport.to_logical(vp, dpi)
    local crt = self.crt
    if crt then
      -- optional CRT pass at window resolution (R3; off by default, never
      -- in smoke runs): it reads screen.canvas and never writes it
      crt:send("u_src_size", { self.w, self.h })
      crt:send("u_scale", vp.scale)
      love.graphics.setShader(crt)
    end
    love.graphics.draw(self.canvas, lx, ly, 0, ls)
    if crt then
      love.graphics.setShader()
      self.crt_executed = true
    end
  else
    local k = vp.prescale
    local pre = ensure_prescaled(self, k)
    love.graphics.setCanvas(pre)
    love.graphics.clear(0, 0, 0, 1)
    love.graphics.draw(self.canvas, 0, 0, 0, k)
    love.graphics.setCanvas()
    love.graphics.draw(pre, vp.x / dpi, vp.y / dpi, 0, (vp.scale / k) / dpi)
  end
end

-- Encodes the current canvas contents as PNG bytes.
function Screen:capture_png()
  return self.canvas:newImageData():encode("png"):getString()
end

return M
