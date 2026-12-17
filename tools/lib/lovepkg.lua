-- Content rules of the packaged game (G3_PLAN §18.6 C6; R3): the built
-- .love must contain every runtime asset and shader and must exclude the
-- art sources, Blender files and tool-, test- and evidence-only files.
-- Pure: works on the list of entry names (`unzip -Z1`).
-- CLI: tools/check_love_package.lua (run by tools/build_love.sh).

local audio = require("config.audio")
local profiles = require("config.presentation").ENVIRONMENTS

local M = {}

M.REQUIRED = {
  "main.lua",
  "conf.lua",
  "config/presentation.lua",
  "config/lighting.lua",
  "config/audio.lua",
  "config/music.lua",
  "src/audio/init.lua",
  "src/audio/backend_love.lua",
  "src/audio/backend_null.lua",
  "src/audio/cues.lua",
  "src/audio/mixer.lua",
  "src/audio/music.lua",
  "config/tuning.lua",
  "assets/manifest.lua",
  "assets/sprites/palette.lua",
  "assets/sprites/light_lut.png",
  "levels/arenas/g2_terrain.lua",
  "levels/arenas/g3_showcase.lua",
  "src/render/post.lua",
  "src/render/lights.lua",
  "src/render/env.lua",
  "src/render/shaders/init.lua",
}
M.ATLASES = { "units", "terrain", "fx", "ui", "items" }
M.SHADERS = { "composite", "bloom_blur", "bloom_down", "bloom_add", "crt" }

-- Lua patterns of names that must never ship.
M.FORBIDDEN = {
  "^art/",
  "^tools/",
  "^tests/",
  "^docs/",
  "^build/",
  "^dist/",
  "^native%-evidence/",
  "^evidence/",
  "%.blend$",
  "%.blend1$",
  "^%.",
  "/%.",
}

function M.required()
  local list = {}
  for _, f in ipairs(M.REQUIRED) do
    list[#list + 1] = f
  end
  for _, a in ipairs(M.ATLASES) do
    list[#list + 1] = "assets/sprites/" .. a .. ".png"
    list[#list + 1] = "assets/sprites/" .. a .. ".lua"
  end
  for _, cue in ipairs(audio.order) do
    for variant = 1, audio.cues[cue].variants do
      list[#list + 1] = audio.asset(cue, variant)
    end
  end
  for _, track in ipairs(audio.music.order) do
    list[#list + 1] = track.path
  end
  local environments = {}
  for name, profile in pairs(profiles) do
    if name ~= "classic" then
      environments[#environments + 1] = profile.terrain
    end
  end
  table.sort(environments)
  for _, path in ipairs(environments) do
    list[#list + 1] = path
    list[#list + 1] = assert(path:match("^(.*)%.lua$")) .. ".png"
  end
  for _, s in ipairs(M.SHADERS) do
    list[#list + 1] = "src/render/shaders/" .. s .. ".glsl"
    list[#list + 1] = "src/render/shaders/" .. s .. ".lua"
  end
  return list
end

-- Problems of a package listing (entry names, directories end with "/").
function M.problems(names)
  local have, problems = {}, {}
  for _, n in ipairs(names) do
    have[n] = true
    for _, pat in ipairs(M.FORBIDDEN) do
      if n:find(pat) then
        problems[#problems + 1] = "forbidden in the package: " .. n
        break
      end
    end
  end
  for _, f in ipairs(M.required()) do
    if not have[f] then
      problems[#problems + 1] = "missing from the package: " .. f
    end
  end
  return problems
end

return M
