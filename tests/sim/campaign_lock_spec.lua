-- The content identity locks (G7_PLAN §2.3, clarification F2). The immutable
-- production lock holds all 50 approved stages, with 01 and 02 preserved
-- from G7-A. The accepted candidate manifest is retained as evidence.

local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")
local level = require("src.sim.level")
local freeze = require("tools.freeze_campaign")
local config = require("config.campaign")

local LOCK = "tests/fixtures/campaign_v1.lock.lua"
local CANDIDATE = "tests/fixtures/campaign_v1.candidate.lua"

local function lock()
  return assert(loadfile(LOCK))()
end

-- literal pins, independent of the lock file (G7_PLAN §1.2, §1.4)
local FROZEN = {
  [1] = {
    file_sha256 = "3de24b0385025265712bcbd093fa5aa8d9b21b7158010e4c2cabd106afac07ea",
    stage_id_1p = "8ecf0892",
    stage_id_2p = "3ef58a5c",
    env = "classic",
    name = "Opening Gate",
  },
  [2] = {
    file_sha256 = "3e51aaaaf1b8aacd431b3710c18433cdd23d8760a73abd50a02349deefd0a82a",
    stage_id_1p = "d32e7fe8",
    stage_id_2p = "6d3df3ab",
    env = "classic",
    name = "Frost Line",
  },
}

describe("campaign identity lock", function()
  it("keeps stages 01 and 02 byte for byte, with their four stage ids", function()
    for id, want in pairs(FROZEN) do
      local text = assert(fs.read(level.stage_file(id)))
      assert.are.equal(want.file_sha256, sha256.hex(text))
      assert.are.same(want, freeze.entry(id, text))
    end
  end)

  it("locks all 50 approved candidate stages and matches the files", function()
    local m = lock()
    assert.are.equal(config.version, m.version)
    for id, entry in pairs(FROZEN) do
      assert.are.same(entry, m.stages[id])
    end
    local candidate = assert(loadfile(CANDIDATE))()
    assert.are.same(candidate.stages, m.stages)
    assert.are.same({}, freeze.verify(m))
  end)

  it("requires a validated candidate identity for every production stage", function()
    local candidate = assert(loadfile(CANDIDATE))()
    assert.are.same({}, freeze.verify(candidate))
    local listed = {}
    for id in pairs(candidate.stages) do
      listed[#listed + 1] = id
    end
    table.sort(listed)
    assert.are.same(config.stages, listed)
  end)

  it("reports every changed field of a locked stage", function()
    local m = lock()
    m.stages[2].stage_id_2p = "00000000"
    m.stages[2].name = "Other"
    local problems = freeze.verify(m)
    assert.are.equal(2, #problems)
    assert.matches("stage 02: name", problems[1])
    assert.matches("stage 02: stage_id_2p", problems[2])
  end)

  it("only ever appends to the production lock", function()
    local m = { version = 1, stages = FROZEN }
    local extra = { file_sha256 = "a", stage_id_1p = "b", stage_id_2p = "c", env = "e", name = "n" }
    local merged = assert(freeze.merge(m, 1, { [3] = extra, [1] = FROZEN[1] }))
    assert.are.same(extra, merged.stages[3])
    assert.are.same(FROZEN[1], merged.stages[1])
    assert.are.same(FROZEN[2], merged.stages[2])
    local changed = { file_sha256 = "x" }
    for k, v in pairs(FROZEN[1]) do
      changed[k] = changed[k] or v
    end
    local res, err = freeze.merge(m, 1, { [1] = changed })
    assert.is_nil(res)
    assert.matches("stage 01 is already locked", err)
    res, err = freeze.merge(m, 2, {})
    assert.is_nil(res)
    assert.matches("version", err)
  end)

  it("round-trips the manifest text", function()
    local text = freeze.render(1, FROZEN, { "header" })
    local m = assert(loadstring(text))()
    assert.are.same({ version = 1, stages = FROZEN }, m)
  end)

  it("needs explicit stages to lock, and never writes without a mode", function()
    local function run(args)
      local p = assert(io.popen("luajit tools/freeze_campaign.lua " .. args .. " 2>&1; echo rc=$?"))
      local out = p:read("*a")
      p:close()
      return out
    end
    local before = assert(fs.read(LOCK))
    assert.matches("rc=2", run("--lock"))
    assert.matches("rc=2", run(""))
    assert.matches("rc=0", run("--check"))
    assert.matches("rc=0", run("--lock --stages=1,2")) -- already locked, identical: no change
    assert.are.equal(before, assert(fs.read(LOCK)))
  end)

  describe("standalone --check", function()
    local dir

    before_each(function()
      dir = os.tmpname()
      os.remove(dir)
      assert.are.equal(0, os.execute("mkdir -p '" .. dir .. "/tests/fixtures'"))
      assert.are.equal(0, os.execute('ln -s "$PWD/levels" "' .. dir .. '/levels"'))
    end)

    after_each(function()
      os.remove(dir .. "/" .. LOCK)
      os.remove(dir .. "/" .. CANDIDATE)
      os.remove(dir .. "/levels")
      os.execute("rmdir '" .. dir .. "/tests/fixtures' '" .. dir .. "/tests' '" .. dir .. "'")
    end)

    local function write(path, stages)
      local f = assert(io.open(path, "wb"))
      assert(f:write(freeze.render(1, stages, {})))
      assert(f:close())
    end

    local function check()
      local p = assert(
        io.popen(
          'repo="$PWD" && cd "'
            .. dir
            .. '" && LUA_PATH="$repo/?.lua;;" '
            .. 'luajit "$repo/tools/freeze_campaign.lua" --check 2>&1; echo rc=$?'
        )
      )
      local out = p:read("*a")
      p:close()
      return out
    end

    it("requires the production lock even if the candidate is present", function()
      local out = check()
      assert.matches("rc=1", out)
      assert.matches(LOCK .. " is missing", out, 1, true)
      write(dir .. "/" .. CANDIDATE, {})
      out = check()
      assert.matches("rc=1", out)
      assert.matches(LOCK .. " is missing", out, 1, true)
    end)

    it("rejects a production lock without a historical stage entry", function()
      write(dir .. "/" .. LOCK, {})
      local out = check()
      assert.matches("rc=1", out)
      assert.matches("stage 01", out)
      assert.matches("stage 02", out)
    end)

    it("rejects a missing late-stage lock row even with a complete candidate", function()
      local stages = lock().stages
      write(dir .. "/" .. CANDIDATE, stages)
      stages[50] = nil
      write(dir .. "/" .. LOCK, stages)
      local out = check()
      assert.matches("rc=1", out)
      assert.matches("missing stage 50", out)
    end)

    it("accepts an absent candidate and verifies it when present", function()
      write(dir .. "/" .. LOCK, lock().stages)
      assert.matches("1 manifest%(s%) match.*rc=0", check())
      write(dir .. "/" .. CANDIDATE, { [2] = FROZEN[2] })
      assert.matches("2 manifest%(s%) match.*rc=0", check())
      local candidate = freeze.entry(2, assert(fs.read(level.stage_file(2))))
      candidate.name = "Changed name"
      write(dir .. "/" .. CANDIDATE, { [2] = candidate })
      local out = check()
      assert.matches("rc=1", out)
      assert.matches("campaign_v1%.candidate%.lua: stage 02: name", out)
    end)
  end)

  it("keeps the environment and the name outside the stage identity", function()
    local text = assert(fs.read("levels/01.lua"))
    local other = text:gsub('env = "classic"', 'env = "winter"', 1)
    other = other:gsub('name = "Opening Gate"', 'name = "Elsewhere"', 1)
    assert.are_not.equal(text, other)
    for players = 1, 2 do
      local a = level.stage_id(assert(level.parse(text, "campaign")), players)
      local b = level.stage_id(assert(level.parse(other, "campaign")), players)
      assert.are.equal(a, b)
    end
  end)
end)
