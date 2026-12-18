local mixer = require("src.audio.mixer")
local config = require("config.audio")

local function request(cue, key)
  local def = config.cues[cue]
  return {
    cue = cue,
    variant = 1,
    group = def.group,
    priority = def.priority,
    pan = 0,
    gain_db = 0,
    key = key,
  }
end

local function harness()
  local owned, count, peak, timeline = {}, 0, 0, {}
  local backend = {
    play = function(r, gain, loop)
      local handle = { cue = r.cue, gain = gain, pan = r.pan, loop = loop, key = r.key }
      owned[handle] = true
      count = count + 1
      peak = math.max(peak, count)
      assert.is_true(count <= 24, "cap checked inside play, including fading sources")
      timeline[#timeline + 1] = { "start", handle }
      return handle
    end,
    voice = function(h, gain, pan)
      assert.is_true(owned[h])
      h.gain, h.pan = gain, pan
      timeline[#timeline + 1] = { "ramp", h, gain }
    end,
    stop = function(h)
      assert.is_true(owned[h])
      owned[h] = nil
      count = count - 1
      timeline[#timeline + 1] = { "stop", h }
    end,
  }
  local function numbers()
    return count, peak
  end
  return mixer.new(backend), timeline, numbers
end

describe("SFX allocation", function()
  it("counts reserved loops and retirees and releases before a global steal starts", function()
    local m, timeline, numbers = harness()
    mixer.install(m, 2)
    mixer.advance(m, {})
    for _, row in ipairs({
      { "shot_enemy", 3 },
      { "shot_enemy_power", 3 },
      { "hit_bound", 3 },
      { "hit_brick", 3 },
      { "explode_small", 4 },
      { "extra_life", 1 },
      { "spawn_marker", 3 },
      { "powerup_spawned", 2 },
    }) do
      for i = 1, row[2] do
        mixer.request(m, request(row[1], i))
      end
    end
    assert.are.equal(24, numbers())
    local first = timeline[5][2]
    assert.are.equal("shot_enemy", first.cue)
    mixer.request(m, request("hq_destroyed", 22))
    assert.are.equal(24, numbers())
    mixer.advance(m, {})
    assert.are.equal(24, numbers())
    assert.near(0.5, first.gain, 0.00001)
    mixer.advance(m, {})
    assert.are.equal(24, numbers())
    assert.are.equal(0, first.gain)
    local stop, start
    for i, row in ipairs(timeline) do
      if row[1] == "stop" and row[2] == first then
        stop = i
      elseif row[1] == "start" and row[2].cue == "hq_destroyed" then
        start = i
      end
    end
    assert.is_true(stop < start)
    assert.are.same({ 24, 24 }, { numbers() })
  end)

  it("uses the oldest voice in the cue pool", function()
    local m, timeline = harness()
    for i = 1, 2 do
      mixer.request(m, request("shot_player", i))
    end
    for i = 3, 5 do
      mixer.request(m, request("shot_enemy", i))
    end
    mixer.request(m, request("bullet_cancel", 6))
    mixer.request(m, request("shot_player", 8))
    mixer.advance(m, {})
    mixer.advance(m, {})
    assert.are.same({ "stop", "start" }, { timeline[#timeline - 1][1], timeline[#timeline][1] })
    assert.are.equal(1, timeline[#timeline - 1][2].key)
    assert.are.equal(8, timeline[#timeline][2].key)
  end)

  it("drops a lower priority voice when its group is full of stronger cues", function()
    local m, timeline, numbers = harness()
    for _, cue in ipairs({ "hit_steel", "hit_armor" }) do
      for i = 1, 3 do
        mixer.request(m, request(cue, i))
      end
    end
    local before = #timeline
    mixer.request(m, request("hit_bound", 1))
    mixer.advance(m, {})
    mixer.advance(m, {})
    assert.are.equal(before, #timeline)
    assert.are.equal(6, numbers())
  end)

  it("attenuates a new voice under density and reserves two skid positions", function()
    local m, timeline, numbers = harness()
    mixer.install(m, 2)
    mixer.advance(m, {})
    for i = 1, 3 do
      mixer.request(m, request("shot_enemy", i))
      mixer.request(m, request("shot_enemy_power", i))
    end
    for i = 1, 3 do
      mixer.request(m, request("hit_steel", i))
    end
    mixer.request(m, request("ice_skid", 1))
    assert.near(math.sqrt(8 / 9), timeline[#timeline][2].gain, 0.000001)
    mixer.request(m, request("ice_skid", 2))
    mixer.request(m, request("ice_skid", 3))
    assert.are.equal(13, numbers())
    mixer.advance(m, {})
    mixer.advance(m, {})
    assert.are.equal(13, numbers())
  end)

  it("ramps a movement loop over six/ten ticks, follows pan and retires on install", function()
    local m, timeline, numbers = harness()
    mixer.install(m, 1)
    local run = { { moving = true, pan = -0.3 } }
    mixer.advance(m, run)
    local tread = timeline[1][2]
    assert.is_true(tread.loop)
    assert.near(1 / 6, tread.gain, 0.000001)
    for _ = 1, 5 do
      mixer.advance(m, run)
    end
    assert.near(1, tread.gain, 0.000001)
    assert.are.equal(-0.3, tread.pan)
    mixer.advance(m, { { moving = false, pan = 0.3 } })
    assert.near(0.9, tread.gain, 0.000001)
    assert.are.equal(0.3, tread.pan)
    for _ = 1, 9 do
      mixer.advance(m, {})
    end
    assert.near(0, tread.gain, 0.000001)
    mixer.install(m, 0)
    mixer.advance(m, {})
    assert.are.equal(1, numbers())
    mixer.advance(m, {})
    assert.are.equal(0, numbers())
  end)

  it("ramps pickup and critical ducking on app ticks", function()
    local m = harness()
    mixer.request(m, request("pickup_clock"))
    mixer.advance(m, {})
    assert.near(0.56 * 10 ^ (-2 / 20), m.music_gain, 0.000001)
    mixer.advance(m, {})
    assert.near(0.56 * 10 ^ (-4 / 20), m.music_gain, 0.000001)
    mixer.request(m, request("extra_life"))
    for _ = 1, 4 do
      mixer.advance(m, {})
    end
    assert.near(0.56 * 10 ^ (-9 / 20), m.music_gain, 0.000001)
    for _ = 1, 110 do
      mixer.advance(m, {})
    end
    assert.near(0.56, m.music_gain, 0.000001)
  end)
end)

describe("G8 live bus controls", function()
  it(
    "mutes live music, sfx and loops independently, and freezes audio until explicit resume",
    function()
      local audio = require("src.audio")
      local null = require("src.audio.backend_null")
      local state = require("src.app.states.arena").new
      local requests = {}
      local sound = audio.new({
        backend_factory = function()
          return null.new(function(action, _, gain)
            requests[#requests + 1] = { action, gain }
          end)
        end,
      })
      local st = state({
        stage = 1,
        players = 1,
        audio = sound,
        read_stage = require("tools.lib.levels").read_stage,
      })
      st:enter()
      for _ = 1, 180 do
        st:tick({ { dir = "up" }, {} })
      end
      sound.volume(100, 0, 100)
      assert.are.same({ "music_gain", 0 }, requests[#requests])
      assert.are.equal("voice", requests[#requests - 1][1])
      assert.is_true(requests[#requests - 1][2] > 0)
      sound.volume(100, 100, 0)
      assert.are.equal("music_gain", requests[#requests][1])
      assert.is_true(requests[#requests][2] > 0)
      assert.are.same({ "voice", 0 }, requests[#requests - 1])
      sound.suspend(true)
      local n = #requests
      sound.events({}, st.world)
      assert.are.equal(n, #requests)
      sound.suspend(false)
      assert.are.equal("resume", requests[#requests][1])
      sound.leave()
      assert.are.equal("stop", requests[#requests][1])
    end
  )
end)
