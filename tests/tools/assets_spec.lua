local assets = require("tools.lib.assets")

local function entry(extra)
  local e =
    { author = "Team", license = "Proprietary", source = "original", tool = "build_sprites" }
  for k, v in pairs(extra or {}) do
    e[k] = v
  end
  return e
end

describe("asset manifest check", function()
  it("passes when every file has a complete entry", function()
    local files = { "assets/manifest.lua", "assets/sprites/tank.png" }
    local manifest = { files = { ["assets/sprites/tank.png"] = entry() } }
    assert.are.same({}, assets.check(files, manifest))
  end)

  it("flags unlisted files", function()
    local p = assets.check({ "assets/a.png" }, { files = {} })
    assert.are.equal(1, #p)
    assert.matches("missing manifest entry", p[1])
  end)

  it("flags entries without files", function()
    local p = assets.check({}, { files = { ["assets/gone.png"] = entry() } })
    assert.matches("has no file", p[1])
  end)

  it("flags incomplete entries", function()
    local p = assets.check({ "assets/a.png" }, { files = { ["assets/a.png"] = { author = "x" } } })
    assert.are.equal(3, #p)
  end)

  it("requires the placeholder flag to match the filename", function()
    local p = assets.check(
      { "assets/tank_PLACEHOLDER.png" },
      { files = { ["assets/tank_PLACEHOLDER.png"] = entry() } }
    )
    assert.matches("placeholder", p[1])
    p = assets.check(
      { "assets/tank_PLACEHOLDER.png" },
      { files = { ["assets/tank_PLACEHOLDER.png"] = entry({ placeholder = true }) } }
    )
    assert.are.same({}, p)
  end)
end)

describe("G5 items atlas assets", function()
  local fs = require("tools.lib.fs")
  local serialize = require("src.core.serialize")
  local manifest = assert(serialize.decode(assert(fs.read("assets/manifest.lua"))))
  local provenance = assert(fs.read("assets/PROVENANCE.md"))

  for _, file in ipairs({ "assets/sprites/items.png", "assets/sprites/items.lua" }) do
    it(file .. " is on disk with a complete manifest and provenance entry", function()
      assert.is_not_nil(fs.read(file), file .. " missing")
      local e = manifest.files[file]
      assert.is_table(e, "no manifest entry")
      assert.is_false(e.placeholder)
      assert.is_nil(file:find("PLACEHOLDER", 1, true))
      assert.matches("art/", e.source)
      assert.matches("build_sprites", e.tool)
      assert.is_truthy(provenance:find("`" .. file .. "`", 1, true), "no PROVENANCE.md row")
    end)
  end

  it("PROVENANCE says the items art is original and not traced", function()
    local row = provenance:match("\n(| `assets/sprites/items%.png`[^\n]*)")
    assert.is_string(row)
    assert.matches("original", row)
    assert.matches("traced", row)
    assert.matches("art/src/items.lua", row, 1, true)
  end)

  it("the whole assets tree is covered by the manifest", function()
    local manifest_check = require("tools.lib.assets")
    assert.are.same({}, manifest_check.check(fs.list_files("assets"), manifest))
  end)
end)
