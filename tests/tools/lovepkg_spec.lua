-- Package content rules (tools/lib/lovepkg.lua; C6, R3).

local lovepkg = require("tools.lib.lovepkg")
local fs = require("tools.lib.fs")

describe("love package rules", function()
  it("every required runtime file exists in the checkout", function()
    for _, f in ipairs(lovepkg.required()) do
      assert.is_not_nil(fs.read(f), f)
    end
  end)

  it("accepts exactly the required set and nothing forbidden", function()
    assert.are.same({}, lovepkg.problems(lovepkg.required()))
  end)

  it("requires both files of each registered production environment", function()
    for _, name in ipairs({ "countryside", "industrial", "winter", "stronghold" }) do
      for _, extension in ipairs({ "lua", "png" }) do
        local missing = "assets/sprites/terrain_" .. name .. "." .. extension
        local files = {}
        for _, path in ipairs(lovepkg.required()) do
          if path ~= missing then
            files[#files + 1] = path
          end
        end
        assert.same({ "missing from the package: " .. missing }, lovepkg.problems(files))
      end
    end
  end)

  it("rejects a missing shader, art sources, Blender files and tools", function()
    local names = {}
    for _, f in ipairs(lovepkg.required()) do
      if f ~= "src/render/shaders/composite.glsl" then
        names[#names + 1] = f
      end
    end
    names[#names + 1] = "art/src/fx.lua"
    names[#names + 1] = "assets/blender/tank.blend"
    names[#names + 1] = "tools/lib/occlusion.lua"
    names[#names + 1] = "tests/fixtures/replays/g3_showcase.lua"
    local text = table.concat(lovepkg.problems(names), "\n")
    assert.truthy(text:find("missing from the package: src/render/shaders/composite.glsl", 1, true))
    assert.truthy(text:find("forbidden in the package: art/src/fx.lua", 1, true))
    assert.truthy(text:find("forbidden in the package: assets/blender/tank.blend", 1, true))
    assert.truthy(text:find("forbidden in the package: tools/lib/occlusion.lua", 1, true))
    assert.truthy(text:find("tests/fixtures/replays/g3_showcase.lua", 1, true))
  end)
end)
