-- CLI: luajit tools/freeze_g7_baseline.lua
--
-- Writes tests/fixtures/replays_g6.sha256.lua: the sha256 of the three
-- rules-3 G6 golden replays, which G7 freezes on top of the 14 earlier ones
-- (G7_PLAN §2.7). The files must be those of main 4c055af (the G6 merge).
-- It refuses to overwrite the manifest; there is no --force.

package.path = "./?.lua;" .. package.path
local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")

local DIR = "tests/fixtures/replays/"
local OUT = "tests/fixtures/replays_g6.sha256.lua"
local NAMES = { "stage01_g6_friendly_fire", "stage01_g6_solo", "stage02_g6_stun_hostile" }

if fs.read(OUT) then
  io.stderr:write(OUT, " exists; frozen data is never regenerated\n")
  os.exit(1)
end

local out = {
  "-- sha256 of the three rules-3 G6 golden replays, taken from main 4c055af (the G6",
  "-- merge) before any G7 change (G7_PLAN §2.7). With replays.sha256.lua they freeze",
  "-- all 17 goldens. Produced by tools/freeze_g7_baseline.lua. Never regenerate it.",
  "-- stylua: ignore",
  "return {",
}
for _, name in ipairs(NAMES) do
  out[#out + 1] = ('  %s = "%s",'):format(name, sha256.hex(assert(fs.read(DIR .. name .. ".lua"))))
end
out[#out + 1] = "}"
out[#out + 1] = ""

local f = assert(io.open(OUT, "wb"))
f:write(table.concat(out, "\n"))
f:close()
print("freeze_g7_baseline: " .. #NAMES .. " files hashed")
