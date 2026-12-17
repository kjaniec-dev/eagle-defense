local audio = require("src.audio")
local config = require("config.audio")

local function stub(fail)
  local status = { decoded = 0, released = 0, allocated = 0, stopped = 0, peak = 0 }
  local fake = {
    sound = {
      newSoundData = function(path)
        assert.matches("_PLACEHOLDER.wav$", path)
        status.decoded = status.decoded + 1
        return {
          getChannelCount = function()
            return 1
          end,
          release = function()
            status.released = status.released + 1
          end,
        }
      end,
    },
    audio = {
      setDistanceModel = function(value)
        status.distance = value
      end,
      newSource = function()
        if fail == "create" then
          error("mock newSource failure")
        end
        status.allocated = status.allocated + 1
        status.peak = math.max(status.peak, status.allocated)
        assert.is_true(status.allocated <= config.voice_cap)
        return {
          setRelative = function(_, value)
            assert.is_true(value)
          end,
          setPosition = function(_, x, _, z)
            status.x, status.z = x, z
          end,
          setVolume = function(_, value)
            status.gain = value
          end,
          setLooping = function(_, value)
            status.loop = value
          end,
          play = function()
            return fail ~= "play"
          end,
          stop = function()
            status.stopped = status.stopped + 1
          end,
          release = function()
            status.allocated = status.allocated - 1
          end,
        }
      end,
    },
  }
  return fake, status
end

describe("mocked LÖVE playback", function()
  local previous
  before_each(function()
    previous = rawget(_G, "love")
  end)
  after_each(function()
    rawset(_G, "love", previous)
  end)

  local function present(a, tick, events)
    return a.events(events or {}, { tick = tick, tanks = {}, tuning = { fast_bullet_level = 1 } })
  end

  it("decodes all mono samples, pans relative to the listener and releases exactly once", function()
    local fake, status = stub()
    rawset(_G, "love", fake)
    local a = audio.new()
    assert.are.equal(64, status.decoded)
    assert.are.equal("none", status.distance)
    present(a, 1, { { type = "bullet_cancel", a = 1, x = 0 } })
    assert.near(-math.sqrt(0.5), status.x, 0.000001)
    assert.near(-math.sqrt(0.5), status.z, 0.000001)
    a.focus(false)
    assert.are.equal(0, status.stopped)
    present(a, 2, { { type = "hq_destroyed" } })
    assert.are.equal(2, status.allocated)
    a.quit()
    a.quit()
    assert.are.same({ 2, 0, 64 }, { status.stopped, status.allocated, status.released })
  end)

  for _, fault in ipairs({ "create", "play", "missing" }) do
    it("falls back once after " .. fault .. " failure and F12 reports off", function()
      local fake, status = stub(fault)
      if fault == "missing" then
        fake.audio = nil
      end
      rawset(_G, "love", fake)
      local notices = {}
      local a = audio.new({
        notice = function(message)
          notices[#notices + 1] = message
        end,
      })
      local events = { { type = "bullet_cancel", a = 1 } }
      assert.are.equal(1, #present(a, 1, events))
      assert.are.equal(1, #present(a, 2, events))
      a.cycle()
      assert.are.equal("off", a.mode())
      assert.are.equal(1, #notices)
      assert.matches("AUDIO OFF:", a.status())
      assert.are.equal(0, status.allocated)
      assert.are.equal(status.decoded, status.released)
      a.quit()
    end)
  end

  it(
    "disabled audio avoids the device and F12 cycles modes without repeating active cues",
    function()
      local fake, status = stub()
      rawset(_G, "love", fake)
      local a = audio.new({ audio = false })
      local r = present(a, 1, { { type = "bullet_cancel", a = 1 } })
      assert.are.equal(1, #r)
      assert.are.equal(0, status.decoded)
      a.cycle()
      assert.are.equal("all", a.mode())
      assert.are.equal(0, status.allocated)
      a.cycle()
      assert.are.equal("sfx", a.mode())
      a.cycle()
      assert.are.equal("off", a.mode())
      assert.are.equal(64, status.released)
      a.quit()
    end
  )

  it("parses the development flags and gates F12 through focus, repeat and automation", function()
    local args = require("src.app.args")
    local App = require("src.app.app")
    local opts = args.parse({ "--audio=off", "--music=off", "--audio-log=build/cues.lua" })
    assert.are.same({ false, false, "build/cues.lua" }, { opts.audio, opts.music, opts.audio_log })
    assert.has_error(function()
      args.parse({ "--audio=quiet" })
    end)
    local saved = {
      audio = App.audio,
      devices = App.devices,
      machine = App.machine,
      automated = App.automated,
      keys_ignored = App.keys_ignored,
    }
    local cycles = 0
    App.audio = {
      cycle = function()
        cycles = cycles + 1
      end,
    }
    App.devices = { focused = false, keypressed = function() end }
    App.machine = { dispatch = function() end }
    App.automated, App.keys_ignored = nil, 0
    App.keypressed("f12", "f12", false)
    App.devices.focused = true
    App.keypressed("f12", "f12", true)
    App.keypressed("f12", "f12", false)
    App.automated = "SMOKE"
    App.keypressed("f12", "f12", false)
    App.audio, App.devices, App.machine = saved.audio, saved.devices, saved.machine
    App.automated, App.keys_ignored = saved.automated, saved.keys_ignored
    assert.are.equal(1, cycles)
  end)
end)
