-- CLI: luajit tools/check_render_purity.lua
-- Fails (exit 1) when a presentation module (src/render, src/audio, src/ui)
-- requires a simulation mutator, calls a step function or assigns into
-- world state (tools/lib/render_purity.lua, G3 plan §7.5).

package.path = "./?.lua;" .. package.path
local purity = require("tools.lib.render_purity")
local fs = require("tools.lib.fs")

local problems, checked = {}, 0
for _, dir in ipairs(purity.DIRS) do
  for _, path in ipairs(fs.list_files(dir, "%.lua$")) do
    checked = checked + 1
    for _, p in ipairs(purity.check_source(path, assert(fs.read(path)))) do
      problems[#problems + 1] = p
    end
  end
end

if checked == 0 then
  io.stderr:write("render-purity: no presentation files found (run from the repo root)\n")
  os.exit(1)
end
if #problems > 0 then
  for _, p in ipairs(problems) do
    io.stderr:write(p, "\n")
  end
  io.stderr:write(("render-purity: %d violation(s)\n"):format(#problems))
  os.exit(1)
end
print(("render-purity: OK (%d presentation files checked)"):format(checked))
