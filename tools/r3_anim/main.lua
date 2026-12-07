-- love tools/r3_anim <frames-dir> <out-base>
-- Assembles the per-tick canvas captures (tick-NNNN.png, written by
-- `love . --capture=A-B --capture-dir=<dir>`) into <out-base>.apng.png at
-- 60 Hz (one frame per simulation tick) and <out-base>-quarter.apng.png at
-- 15 Hz (every 4th tick) for slow review. LÖVE's PNG encoder picks a
-- palette or truecolour per image, and APNG needs one colour type for all
-- frames, so every frame is re-encoded here as 8-bit RGBA (zlib from
-- love.data) before tools/lib/apng.lua assembles them. G3 R3 evidence tool
-- (tools/r3_captures.sh); no new dependency.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. package.path
local apng = require("tools.lib.apng")
local bit = require("bit")

local function be32(n)
  return string.char(
    bit.band(bit.rshift(n, 24), 255),
    bit.band(bit.rshift(n, 16), 255),
    bit.band(bit.rshift(n, 8), 255),
    bit.band(n, 255)
  )
end

local function chunk(kind, data)
  return be32(#data) .. kind .. data .. be32(apng.crc32(kind .. data))
end

-- PNG bytes of image data as 8-bit RGBA (colour type 6, filter 0 rows).
local function png_rgba(img)
  local w, h = img:getDimensions()
  local raw = img:getString()
  local rows = {}
  for y = 0, h - 1 do
    rows[#rows + 1] = "\0" .. raw:sub(y * w * 4 + 1, (y + 1) * w * 4)
  end
  local idat = love.data.compress("string", "zlib", table.concat(rows), 9)
  local ihdr = be32(w) .. be32(h) .. string.char(8, 6, 0, 0, 0)
  return "\137PNG\r\n\26\n" .. chunk("IHDR", ihdr) .. chunk("IDAT", idat) .. chunk("IEND", "")
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local function write(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
  print("r3_anim: " .. path)
end

function love.load(args)
  local dir, base = args[1], args[2]
  assert(dir and base, "usage: love tools/r3_anim <frames-dir> <out-base>")
  local names = {}
  local p = assert(io.popen('ls "' .. dir .. '"'))
  for name in p:lines() do
    if name:match("^tick%-%d+%.png$") then
      names[#names + 1] = name
    end
  end
  p:close()
  table.sort(names)
  assert(#names > 1, "r3_anim: fewer than two frames in " .. dir)
  local frames = {}
  for i, name in ipairs(names) do
    local img = love.image.newImageData(love.filesystem.newFileData(read(dir .. "/" .. name), name))
    frames[i] = png_rgba(img)
  end
  write(base .. ".apng.png", apng.assemble(frames, 1, 60))
  local quarter = {}
  for i = 1, #frames, 4 do
    quarter[#quarter + 1] = frames[i]
  end
  if #quarter > 1 then
    write(base .. "-quarter.apng.png", apng.assemble(quarter, 1, 15))
  end
  love.event.quit(0)
end
