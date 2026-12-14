-- Campaign content rules (G7_PLAN §2.3, G7_CAMPAIGN §E.1, clarification F1):
-- canonical placement, environment equals chapter, unique names, player-spawn
-- reachability and the creative lint L1-L9. Every rule has a fixture that
-- passes the authoritative loader and breaks that rule only.

local fs = require("tools.lib.fs")
local level = require("src.sim.level")
local serialize = require("src.core.serialize")
local lint = require("tools.lib.campaign_lint")
local validate = require("tools.validate_levels")

local DIR = "tests/fixtures/levels/"
local KEYS = { "B", "S", "W", "F", "I" }

-- the fixture's own terrain mix, so that only the composition fixture breaks L8
local function mix_of(text)
  local data = assert(serialize.decode(text))
  local mix = {}
  for _, k in ipairs(KEYS) do
    local _, n = table.concat(data.map):gsub(k, "")
    mix[k] = 100 * n / 676
  end
  return mix
end

local function design_for(file, text)
  local mix = mix_of(text)
  if file == "composition" then
    mix.B = mix.B + 20
  end
  return { sym = file == "symmetry" and "M" or "A", mix = mix }
end

describe("campaign content rules", function()
  it("accepts a map that satisfies every rule", function()
    local text = assert(fs.read(DIR .. "valid/campaign_content.lua"))
    assert.is_not_nil(level.parse(text, "campaign"))
    local res = lint.check_stage(text, { design = design_for("", text) })
    assert.are.same({}, res.errors)
  end)

  it("rejects each content fixture for its own rule only", function()
    local files = fs.list_files(DIR .. "content_invalid", "%.lua$")
    assert.are.equal(11, #files)
    for _, path in ipairs(files) do
      local file = path:match("([^/]+)%.lua$")
      local text = assert(fs.read(path))
      local expect = assert(text:match("\n%-%- expect: ([^\n]+)"), path)
      assert.is_not_nil(level.parse(text, "campaign"), path .. ": the loader must accept it")
      local res = lint.check_stage(text, { design = design_for(file, text) })
      assert.is_true(#res.errors >= 1, path .. ": no error")
      for _, e in ipairs(res.errors) do
        assert.are.equal(1, e:find(expect, 1, true), path .. ": unexpected: " .. e)
      end
    end
  end)

  it("only reports the creative lint for the frozen stages 01 and 02 (F1)", function()
    local text = assert(fs.read(DIR .. "content_invalid/clearance.lua"))
    local design = design_for("clearance", text)
    for id = 1, 2 do
      local legacy = text:gsub("id = 3,", "id = " .. id .. ",", 1)
      local res = lint.check_stage(legacy, { design = design })
      assert.are.same({}, res.errors)
      local reported = false
      for _, w in ipairs(res.warnings) do
        reported = reported or w:find("L5 two-wide clearance", 1, true) ~= nil
      end
      assert.is_true(reported)
    end
    -- placement, environment and player reachability still block them
    local moved = assert(fs.read(DIR .. "content_invalid/placement.lua"))
    local res = lint.check_stage((moved:gsub("id = 3,", "id = 1,", 1)), {
      design = design_for("placement", moved),
    })
    assert.is_true(#res.errors >= 1)
  end)

  it("reports loader problems as errors", function()
    local res = lint.check_stage("return {}", {})
    assert.is_true(#res.errors >= 1)
  end)

  it("warns about a spawn without an open path to the HQ, and not otherwise", function()
    local open = lint.check_stage(assert(fs.read(DIR .. "valid/campaign_content.lua")), {})
    for _, w in ipairs(open.warnings) do
      assert.is_nil(w:find("open path", 1, true))
    end
    local walled = lint.check_stage(assert(fs.read(DIR .. "content_invalid/drop_space.lua")), {})
    local found = 0
    for _, w in ipairs(walled.warnings) do
      found = found + (w:find("open path", 1, true) and 1 or 0)
    end
    assert.are.equal(3, found)
  end)

  it("requires unique stage names", function()
    assert.are.same({}, lint.check_names({ { id = 1, name = "A" }, { id = 2, name = "B" } }))
    local errs = lint.check_names({ { id = 1, name = "Red Maze" }, { id = 7, name = "red maze" } })
    assert.are.equal(1, #errs)
    assert.matches("name:", errs[1])
    assert.matches("01", errs[1])
    assert.matches("07", errs[1])
  end)

  it("reports the frozen stages' facts: paths as audited, incompatibilities not fatal", function()
    local s1 = lint.check_stage(assert(fs.read("levels/01.lua")), {})
    local s2 = lint.check_stage(assert(fs.read("levels/02.lua")), {})
    assert.are.same({}, s1.errors)
    assert.are.same({}, s2.errors)
    -- G7_CAMPAIGN §B.4 (brick passable / brick blocking), left, center, right
    assert.are.same({ 31, 21, 31 }, s1.info.path_brick_passable)
    assert.are.same({ 31, 35, 31 }, s1.info.path_brick_blocking)
    assert.are.same({ 31, 27, 31 }, s2.info.path_brick_passable)
    assert.are.same({ 33, 29, 33 }, s2.info.path_brick_blocking)
  end)

  it("runs over the whole tree from tools/validate_levels.lua", function()
    local res = validate.check_content()
    assert.are.same({}, res.errors)
  end)
end)
