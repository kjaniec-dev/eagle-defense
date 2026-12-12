-- The 14 golden replay files that existed before G6 are frozen byte for byte
-- (G6_PLAN §6.4, owner clarification C4). tests/fixtures/replays.sha256.lua
-- holds their sha256, taken from the unmodified G5 baseline (main 6bfb3d8) by
-- tools/freeze_g6_baseline.lua. Any edit or regeneration of one of them fails
-- here; the new rules-3 fixtures (*_g6_*) are new files, outside the manifest.

local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")

local DIR = "tests/fixtures/replays/"
local MANIFEST = assert(loadfile("tests/fixtures/replays.sha256.lua"))()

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
    -- every manifest file is present; every other file is a new G6 fixture
    local extra = {}
    for _, name in ipairs(names_in_dir()) do
      if not MANIFEST[name] then
        assert.is_truthy(
          name:find("_g6_", 1, true),
          name .. ": an unlisted golden must be a G6 fixture"
        )
        extra[#extra + 1] = name
      end
    end
    for _, name in ipairs(names) do
      assert.is_truthy(fs.read(DIR .. name .. ".lua"), name .. " is missing")
    end
    assert.is_true(#extra >= 3) -- the three rules-3 fixtures of WP3
  end)

  for name, want in pairs(MANIFEST) do
    it(name .. " is byte for byte the G5 baseline file", function()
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
