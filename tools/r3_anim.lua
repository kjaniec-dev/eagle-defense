-- CLI: luajit tools/r3_anim.lua <frames-dir> <out-base>
-- Assembles the per-tick canvas captures (tick-NNNN.png, written by
-- `love . --capture=A-B --capture-dir=<dir>`) into <out-base>.apng.png at
-- 60 Hz (one frame per simulation tick) and a 15 Hz preview
-- <out-base>-quarter.apng.png (every 4th tick) for slow review. G3 R3
-- evidence tool (tools/r3_captures.sh); pure Lua, no new dependency.

package.path = "./?.lua;" .. package.path
local apng = require("tools.lib.apng")

local dir, base = arg[1], arg[2]
assert(dir and base, "usage: luajit tools/r3_anim.lua <frames-dir> <out-base>")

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
  local f = assert(io.open(dir .. "/" .. name, "rb"))
  frames[i] = f:read("*a")
  f:close()
end

local function write(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
  print("r3_anim: " .. path)
end

write(base .. ".apng.png", apng.assemble(frames, 1, 60))
local quarter = {}
for i = 1, #frames, 4 do
  quarter[#quarter + 1] = frames[i]
end
if #quarter > 1 then
  write(base .. "-quarter.apng.png", apng.assemble(quarter, 1, 15))
end
