-- CLI: luajit tools/check_love_package.lua <path.love>
-- Fails (exit 1) when the package misses a runtime asset or shader or
-- contains a source-, tool- or test-only file (tools/lib/lovepkg.lua).

package.path = "./?.lua;" .. package.path
local lovepkg = require("tools.lib.lovepkg")

local path = assert(arg[1], "usage: luajit tools/check_love_package.lua <path.love>")
local p = assert(io.popen('unzip -Z1 "' .. path .. '"'))
local names = {}
for line in p:lines() do
  names[#names + 1] = line
end
p:close()
local problems = lovepkg.problems(names)
if #problems > 0 then
  for _, m in ipairs(problems) do
    io.stderr:write("love-package: ", m, "\n")
  end
  os.exit(1)
end
print(
  ("love-package: OK (%d entries; %d required runtime files; no source or tool files)"):format(
    #names,
    #lovepkg.required()
  )
)
