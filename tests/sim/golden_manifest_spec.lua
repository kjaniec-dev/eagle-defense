-- All 17 golden replay files that existed before G7 are frozen byte for byte
-- (G7_PLAN §2.7, clarification F2): the 14 pre-G6 files in
-- tests/fixtures/replays.sha256.lua (from main 6bfb3d8, G6_PLAN §6.4) and the
-- three rules-3 G6 files in tests/fixtures/replays_g6.sha256.lua (from main
-- 4c055af, tools/freeze_g7_baseline.lua). Any edit or regeneration of one of
-- them fails here; later fixtures must be *_g7_* files.

local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")

local DIR = "tests/fixtures/replays/"
local MANIFEST = assert(loadfile("tests/fixtures/replays.sha256.lua"))()
local G6_MANIFEST = assert(loadfile("tests/fixtures/replays_g6.sha256.lua"))()

local function names_in_dir()
  local names = {}
  for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
    names[#names + 1] = path:match("([^/]+)%.lua$")
  end
  table.sort(names)
  return names
end

describe("golden file manifest", function()
  it("computes SHA-256 correctly (known vectors, portable pure Lua)", function()
    assert.are.equal(
      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      sha256.hex("")
    )
    assert.are.equal(
      "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
      sha256.hex("abc")
    )
    assert.are.equal(
      "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
      sha256.hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
    )
    assert.are.equal(
      "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
      sha256.hex(string.rep("a", 1000))
    )
  end)

  it("lists exactly the 14 pre-G6 goldens: 11 rules-1 and 3 rules-2", function()
    local names, rules2 = {}, 0
    for name in pairs(MANIFEST) do
      names[#names + 1] = name
      if name:find("_g5_", 1, true) then
        rules2 = rules2 + 1
      end
    end
    table.sort(names)
    assert.are.equal(14, #names)
    assert.are.equal(3, rules2)
    for _, name in ipairs(names) do
      assert.is_truthy(fs.read(DIR .. name .. ".lua"), name .. " is missing")
    end
  end)

  it("lists exactly the three G6 goldens in the second manifest", function()
    local names = {}
    for name in pairs(G6_MANIFEST) do
      names[#names + 1] = name
    end
    table.sort(names)
    assert.are.same(
      { "stage01_g6_friendly_fire", "stage01_g6_solo", "stage02_g6_stun_hostile" },
      names
    )
  end)

  it("freezes 17 files; every other file in the directory is a G7 fixture", function()
    local frozen = 0
    for _, name in ipairs(names_in_dir()) do
      if MANIFEST[name] or G6_MANIFEST[name] then
        frozen = frozen + 1
      else
        assert.is_truthy(name:find("_g7_", 1, true), name .. ": an unlisted golden must be _g7_")
      end
    end
    assert.are.equal(17, frozen)
    for name in pairs(G6_MANIFEST) do
      assert.is_nil(MANIFEST[name])
      assert.is_truthy(fs.read(DIR .. name .. ".lua"), name .. " is missing")
    end
  end)

  for name, want in pairs(MANIFEST) do
    it(name .. " is byte for byte the G5 baseline file", function()
      local text = assert(fs.read(DIR .. name .. ".lua"))
      assert.are.equal(want, sha256.hex(text))
    end)
  end

  for name, want in pairs(G6_MANIFEST) do
    it(name .. " is byte for byte the G6 baseline file", function()
      local text = assert(fs.read(DIR .. name .. ".lua"))
      assert.are.equal(want, sha256.hex(text))
    end)
  end

  it("detects a single changed byte", function()
    local text = assert(fs.read(DIR .. "stage01_win.lua"))
    assert.are_not.equal(MANIFEST.stage01_win, sha256.hex(text .. "\n"))
    assert.are_not.equal(MANIFEST.stage01_win, sha256.hex(text:sub(1, -2)))
  end)
end)
