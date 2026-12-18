local assets = require("tools.lib.assets")

local function entry(extra)
  local e = {
    author = "Team",
    license = "Proprietary",
    source = "original",
    tool = "build_sprites",
    ai_assisted = false,
    generator = "tools/build_sprites",
    params = "art/src",
    reproducibility = "bit-exact",
    sha256 = string.rep("0", 64),
    third_party = {},
  }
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
    -- license, source, tool, generator, params, reproducibility, ai_assisted,
    -- sha256, third_party
    assert.are.equal(9, #p)
  end)

  -- The provenance fields of G7_PLAN §5.4 (T-11).
  local function problems_of(extra, hash_of)
    local manifest = { files = { ["assets/a.png"] = entry(extra) } }
    return assets.check({ "assets/a.png" }, manifest, hash_of)
  end

  it("requires ai_assisted to be a boolean", function()
    assert.are.same({}, problems_of({ ai_assisted = true }))
    assert.matches("ai_assisted", problems_of({ ai_assisted = "yes" })[1])
  end)

  it("accepts only the three reproducibility forms", function()
    local encoded = "pcm-exact; encoded by oggenc 1.4.2 -q5"
    assert.are.same({}, problems_of({ reproducibility = "manual" }))
    assert.are.same({}, problems_of({ reproducibility = encoded }))
    for _, bad in ipairs({ "exact", "pcm-exact", "pcm-exact; encoded by " }) do
      assert.matches("reproducibility", problems_of({ reproducibility = bad })[1], nil, true)
    end
  end)

  it("pins the shipped file by its sha256", function()
    local function hash_of()
      return string.rep("a", 64)
    end
    assert.are.same({}, problems_of({ sha256 = string.rep("a", 64) }, hash_of))
    assert.matches("does not match", problems_of({}, hash_of)[1])
    for _, bad in ipairs({ "abc", string.rep("A", 64), string.rep("g", 64) }) do
      assert.matches("sha256", problems_of({ sha256 = bad })[1])
    end
  end)

  it("requires third_party to list authoring tools with name and licence", function()
    local tool = { name = "Blender", license = "GNU GPL", role = "authoring tool" }
    assert.are.same({}, problems_of({ third_party = { tool } }))
    for _, bad in ipairs({
      "none",
      { "Blender" },
      { { name = "Blender", role = "authoring tool" } },
      { { name = "Blender", license = "GNU GPL", role = "runtime" } },
      { tool, extra = true },
    }) do
      assert.matches("third_party", problems_of({ third_party = bad })[1])
    end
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

  it("the whole assets tree is covered by the manifest, byte for byte", function()
    local sha256 = require("tools.lib.sha256")
    local function hash_of(path)
      return sha256.hex(assert(fs.read(path)))
    end
    assert.are.same({}, assets.check(fs.list_files("assets"), manifest, hash_of))
  end)

  it("registers every AI-assisted file in the PROVENANCE.md register", function()
    local register = assert(provenance:match("\n## AI%-assisted content register\n(.-)\n## "))
    local n = 0
    for path, e in pairs(manifest.files) do
      assert.is_true(e.ai_assisted ~= nil, path)
      if e.ai_assisted then
        n = n + 1
        assert.is_truthy(register:find("`" .. path .. "`", 1, true), path .. " not registered")
      end
    end
    assert.is_true(n >= 12)
  end)
end)
