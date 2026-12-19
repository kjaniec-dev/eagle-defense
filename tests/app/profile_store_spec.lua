local P = require("tests.app.product_helpers")
local M = require("src.app.profile_store")
local serialize = require("src.core.serialize")
local sha256 = require("tools.lib.sha256")

local A, B = unpack(M.FILES)

local function prepare(fs)
  local save = M.open(fs, P.model)
  save:mutate(function(v)
    return P.model.install(v, 1, 11)
  end)
  assert.is_true(save:flush())
  return save
end

local function envelope(schema, sequence, campaign)
  local payload = P.model.defaults()
  payload.campaign = campaign or payload.campaign
  payload.settings.flash = "reduced"
  local result = { schema = schema, sequence = sequence, payload = payload }
  result.checksum = sha256.hex(serialize.encode(result))
  return serialize.encode(result)
end

describe("G8 A/B save and recovery", function()
  it("recovers a torn inactive slot and never truncates the surviving snapshot", function()
    local fs = P.fs()
    local save = prepare(fs)
    local original = fs.files[A]
    save:mutate(function(value)
      return P.model.install(value, 1, 12)
    end)
    fs.writable = function(path, bytes)
      fs.files[path] = bytes:sub(1, 20)
      return true
    end
    assert.is_false(save:flush())
    assert.are.equal(original, fs.files[A])
    fs.writable = nil
    local loaded = M.open(fs, P.model)
    assert.are.equal(11, loaded.value.progress[1].highest_stage)
    assert.are.equal(fs.files[B], fs.files[B .. ".corrupt"])
  end)

  it("retries the same logical write after read-back failure before a newer mutation", function()
    local fs = P.fs()
    local save = prepare(fs)
    save:mutate(function(v, seq)
      return P.model.finish(v, seq, 1, 11, false, 100)
    end)
    fs.readable = function()
      return nil
    end
    assert.is_false(save:flush())
    assert.are.equal(1, save.sequence)
    local partial = fs.files[B]
    save:mutate(function(v)
      v.settings.vsync = false
      return true
    end)
    fs.readable = nil
    local reload = M.open(fs, P.model)
    assert.are.equal(1, #reload.value.scores[1])
    assert.is_true(save:flush())
    assert.are.equal(partial, fs.files[B])
    assert.is_true(save:flush())
    reload = M.open(fs, P.model)
    assert.are.equal(1, #reload.value.scores[1])
    assert.are.equal(2, reload.value.scores[1][1].order)
    assert.is_false(reload.value.settings.vsync)
  end)

  it("protects checksum-valid future schemas and other campaign progress", function()
    local fs = P.fs()
    prepare(fs)
    fs.files[B] = envelope(2, 2)
    local save = M.open(fs, P.model)
    assert.are.equal(11, save.value.progress[1].highest_stage)
    assert.matches("newer version", save:status())
    assert.is_false(save:flush())
    assert.are.equal(1, fs.writes)
    fs.files[B] = envelope(1, 2, 99)
    save = M.open(fs, P.model)
    assert.are.equal(1, save.value.progress[1].highest_stage)
    assert.are.equal("reduced", save.value.settings.flash)
    assert.matches("Other campaign", save:status())
  end)

  it("prefers A on a sequence tie and rejects a bad digest", function()
    local fs = P.fs()
    prepare(fs)
    fs.files[B] = envelope(1, 1)
    local save = M.open(fs, P.model)
    assert.are.equal(11, save.value.progress[1].highest_stage)
    assert.matches("slots disagree", save:status())
    fs.files[B] = envelope(1, 2):gsub("reduced", "off")
    save = M.open(fs, P.model)
    assert.are.equal(1, save.sequence)
    assert.are.equal(fs.files[B], fs.files[B .. ".corrupt"])
  end)

  it("keeps oversized and unrecoverable files untouched", function()
    local fs = P.fs()
    fs.files[A] = string.rep("a", 65537)
    fs.readable = function()
      error("too large to read")
    end
    local save = M.open(fs, P.model)
    assert.is_false(save:flush())
    assert.are.equal(65537, #fs.files[A])
    assert.are.equal(0, fs.writes)
    fs.files[A] = "torn"
    fs.readable = nil
    fs.writable = function()
      return false
    end
    save = M.open(fs, P.model)
    assert.matches("backup failed", save:status())
    assert.is_false(save:flush())
    assert.are.equal("torn", fs.files[A])
  end)
end)
