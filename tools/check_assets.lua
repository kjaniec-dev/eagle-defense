-- CLI: luajit tools/check_assets.lua
-- Verifies assets/manifest.lua covers every file under assets/, with complete
-- provenance and the sha256 of each shipped file.

package.path = "./?.lua;" .. package.path
local wav = require("tools.audio_lib.wav")
local assets = require("tools.lib.assets")
local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local sha256 = require("tools.lib.sha256")

local text = assert(fs.read("assets/manifest.lua"), "assets/manifest.lua missing")
local manifest, err = serialize.decode(text)
if not manifest then
  io.stderr:write("assets: cannot parse manifest: ", tostring(err), "\n")
  os.exit(1)
end

local files = fs.list_files("assets")
local problems = assets.check(files, manifest, function(path)
  return sha256.hex(assert(fs.read(path)))
end)
local inventory = assert(
  fs.read("docs/evidence/G7/music/approved-audio.sha256"),
  "approved audio inventory missing"
)
local approved = {}
for line in inventory:gmatch("[^\n]+") do
  local digest, path = line:match("^([0-9a-f]+)  (assets/audio/[%w/_.%-]+)$")
  if not digest or #digest ~= 64 then
    problems[#problems + 1] = "malformed approved audio entry: " .. line
  elseif approved[path] then
    problems[#problems + 1] = path .. ": duplicate approved audio entry"
  else
    approved[path] = true
    local entry = manifest.files[path]
    if not entry or entry.sha256 ~= digest then
      problems[#problems + 1] = path .. ": SHA-256 differs from owner-approved audio"
    end
  end
end
for _, path in ipairs(files) do
  if path:match("^assets/audio/") and not approved[path] then
    problems[#problems + 1] = path .. ": missing from approved audio inventory"
  end
  if path:match("^assets/audio/sfx/.*%.wav$") then
    local bytes = assert(fs.read(path))
    local entry = manifest.files[path]
    local ok, why = wav.validate(bytes, 1)
    if not ok then
      problems[#problems + 1] = path .. ": " .. why
    end
    if not entry or entry.size ~= #bytes then
      problems[#problems + 1] = path .. ": WAV size differs from manifest"
    end
  end
end
if #problems > 0 then
  for _, p in ipairs(problems) do
    io.stderr:write(p, "\n")
  end
  io.stderr:write(("assets: %d problem(s)\n"):format(#problems))
  os.exit(1)
end
print(("assets: OK (%d files, manifest consistent)"):format(#files))
