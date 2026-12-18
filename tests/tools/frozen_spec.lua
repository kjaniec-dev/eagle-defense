-- No tool can rewrite a frozen golden (G7_PLAN §2.7, clarification F2):
-- tools/lib/frozen.lua knows the 17 files of the two sha256 manifests, and
-- every fixture-writing tool writes through it.

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local frozen = require("tools.lib.frozen")

local DIR = "tests/fixtures/replays/"
local WRITERS = {
  "tools/update_goldens.lua",
  "tools/gen_g1_replay_inputs.lua",
  "tools/gen_g2_replay_inputs.lua",
  "tools/gen_g3_replay_inputs.lua",
  "tools/gen_g4_replay_inputs.lua",
  "tools/gen_g5_replay_inputs.lua",
  "tools/gen_g6_replay_inputs.lua",
  "tools/gen_g7_replay_inputs.lua",
}

local function run(cmd)
  local p = assert(io.popen(cmd .. " 2>&1; echo rc=$?"))
  local out = p:read("*a")
  p:close()
  return out
end

local function snapshot()
  local out = {}
  for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
    out[path] = fs.read(path)
  end
  return out
end

describe("frozen goldens", function()
  it("knows all 17 files and nothing else", function()
    local n = 0
    for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
      if not path:find("_g7_", 1, true) then
        n = n + 1
        assert.is_true(frozen.is_frozen(path), path)
      end
    end
    assert.are.equal(17, n)
    assert.is_false(frozen.is_frozen(DIR .. "stage47_g7_stronghold.lua"))
    assert.is_false(frozen.is_frozen("/tmp/anything.lua"))
  end)

  it("refuses to open a frozen file for writing, and opens another one", function()
    for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
      if not path:find("_g7_", 1, true) then
        local before = fs.read(path)
        local f, err = frozen.open_write(path)
        assert.is_nil(f)
        assert.matches("frozen", err)
        assert.are.equal(before, fs.read(path))
      end
    end
    local tmp = os.tmpname()
    local f = assert(frozen.open_write(tmp))
    f:write("x")
    f:close()
    assert.are.equal("x", fs.read(tmp))
    os.remove(tmp)
  end)

  it("every fixture-writing tool writes only through the guard", function()
    for _, tool in ipairs(WRITERS) do
      local text = assert(fs.read(tool))
      assert.is_truthy(text:find("frozen.open_write", 1, true), tool .. ": no guarded write")
      assert.is_nil(text:find('io.open%([^)]*, "wb"%)'), tool .. ": an unguarded write")
    end
    -- and no other tool writes into the fixtures directory unguarded
    for _, path in ipairs(fs.list_files("tools", "%.lua$")) do
      local text = assert(fs.read(path))
      if text:find("fixtures/replays", 1, true) and text:find('"wb"', 1, true) then
        assert.is_truthy(
          text:find("frozen", 1, true) or path:find("freeze_", 1, true),
          path .. ": writes files and names the replay fixtures without the guard"
        )
      end
    end
  end)

  it("a generator run cannot rewrite a frozen golden", function()
    local before = snapshot()
    local out = run("luajit tools/gen_g1_replay_inputs.lua")
    assert.matches("frozen", out)
    assert.is_nil(out:find("rc=0", 1, true))
    assert.are.same(before, snapshot())
  end)

  it("update_goldens refuses a stale frozen G6 golden and only reports a fresh one", function()
    -- a copy under the frozen name, outside the fixtures directory
    local dir = os.tmpname()
    os.remove(dir)
    os.execute("mkdir " .. dir)
    local path = dir .. "/stage01_g6_solo.lua"
    local r = assert(serialize.decode(assert(fs.read(DIR .. "stage01_g6_solo.lua"))))
    r.checkpoints[3][2] = "00000000"
    local stale = serialize.encode(r)
    local f = assert(io.open(path, "wb"))
    f:write(stale)
    f:close()
    local out = run("luajit tools/update_goldens.lua " .. path)
    assert.matches("refusing to rewrite a frozen golden", out)
    assert.matches("rc=1", out)
    assert.are.equal(stale, assert(fs.read(path)))
    os.remove(path)
    os.execute("rmdir " .. dir)
  end)
end)
