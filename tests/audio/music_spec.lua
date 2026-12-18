local music = require("src.audio.music")
local audio = require("src.audio")
local backend = require("src.audio.backend_null")
local arena = require("src.app.states.arena")
local levels = require("tools.lib.levels")
local H = require("tests.sim.helpers")

local function tracks()
  local function track(name, ticks)
    return { path = name, ticks = ticks }
  end
  local bar_frames = {}
  for i = 0, 29 do
    bar_frames[i + 1] = i * 14700
  end
  return {
    themes = {
      classic = { path = "classic", samples = 441000, bar_frames = bar_frames, stream = true },
      countryside = { path = "country", samples = 441000, bar_frames = bar_frames, stream = true },
    },
    stingers = { classic = track("intro", 3), countryside = track("country intro", 4) },
    tally = track("clear", 5),
    over = track("defeat", 4),
    complete = { path = "complete", ticks = 7, stream = true },
  }
end

local function harness()
  local owned, log = {}, {}
  local function stop(handle)
    assert.is_true(owned[handle])
    owned[handle] = nil
    log[#log + 1] = { "stop", handle.path }
  end
  local adapter = backend.new()
  adapter.open_music = function(track)
    local handle = { path = track.path }
    owned[handle] = true
    log[#log + 1] = { "open", track.path }
    return handle
  end
  adapter.play_music = function(handle, sample, loop)
    assert.is_true(owned[handle])
    log[#log + 1] = { "play", handle.path, sample, loop }
  end
  adapter.music_gain = function(handle, gain)
    assert.is_true(owned[handle])
    log[#log + 1] = { "gain", handle.path, gain }
  end
  local sfx_stop = adapter.stop
  adapter.stop = function(handle)
    if handle.path then
      stop(handle)
    else
      sfx_stop(handle)
    end
  end
  local m = music.new(adapter, tracks())
  return m, log, owned, adapter
end

local function ticks(m, n)
  for _ = 1, n do
    music.advance(m, 0.56)
  end
end

describe("music lifecycle with test track descriptors", function()
  it("plays stinger, theme, shortened tally fade, jingle and bar-aligned resume", function()
    local m, log = harness()
    music.stage_start(m, "classic", true)
    assert.are.same({ "play", "intro", 0, false }, log[#log])
    ticks(m, 3)
    assert.are.same({ "play", "classic", 0, true }, log[#log])
    ticks(m, 22)
    music.outcome(m, "stage_clear")
    ticks(m, 2)
    music.result(m, "tally")
    ticks(m, 10)
    assert.are.same({ "play", "clear", 0, false }, log[#log])
    ticks(m, 5)
    assert.are.same({ "stop", "clear" }, log[#log])
    music.stage_start(m, "classic", false)
    ticks(m, 3)
    assert.are.same({ "play", "classic", 29400, true }, log[#log])
    music.stage_start(m, "classic", true)
    ticks(m, 3)
    assert.are.same({ "play", "classic", 0, true }, log[#log])
  end)

  it("chooses the next bar from the backend clock and wraps the last bar", function()
    local m, log, _, adapter = harness()
    local cursor = 14700
    adapter.music_position = function()
      return cursor
    end
    music.stage_start(m, "classic", true)
    ticks(m, 3)
    music.outcome(m, "stage_clear")
    ticks(m, 60)
    music.stage_start(m, "classic", false)
    ticks(m, 3)
    assert.are.same({ "play", "classic", 29400, true }, log[#log])
    cursor = 440999
    music.outcome(m, "stage_clear")
    ticks(m, 60)
    music.stage_start(m, "classic", false)
    ticks(m, 3)
    assert.are.same({ "play", "classic", 0, true }, log[#log])
  end)

  it("warms without playing, releases the outgoing theme and clears warmed resources", function()
    local m, log, owned = harness()
    music.stage_start(m, "classic", true)
    ticks(m, 3)
    music.prepare(m, "countryside")
    assert.are.same({ "open", "country" }, log[#log])
    music.stage_start(m, "countryside", false)
    ticks(m, 20)
    assert.are.same({ "play", "country intro", 0, false }, log[#log])
    ticks(m, 4)
    assert.are.same({ "play", "country", 0, true }, log[#log])
    music.prepare(m, "classic")
    music.discard(m)
    assert.are.same({ "stop", "classic" }, log[#log])
    music.stage_start(m, nil, true)
    assert.are.same({ "stop", "country" }, log[#log])
    assert.is_nil(next(owned))
    music.quit(m)
  end)

  it("sends a fresh audio install through F2, F6, F7 and R", function()
    local _, log, owned, adapter = harness()
    local a = audio.new({
      tracks = tracks(),
      backend_factory = function()
        return adapter
      end,
    })
    local st = arena.new({
      stage = 10,
      players = 1,
      rules = 3,
      read_stage = levels.read_stage,
      audio = a,
      quit = function() end,
    })
    local function step(n)
      for _ = 1, n do
        st:tick(H.frame(nil))
      end
    end
    st:enter()
    step(4)
    st:keypressed("f2")
    step(3)
    assert.are.same({ "play", "classic", 0, true }, log[#log])
    st:keypressed("f6")
    assert.are.equal(11, st.stage)
    step(24)
    assert.are.same({ "play", "country", 0, true }, log[#log])
    st:keypressed("f7")
    step(4)
    assert.are.same({ "play", "country", 0, true }, log[#log])
    st.world.outcome, st.world.outcome_tick = "defeat", st.world.tick
    st:enter_result()
    st:keypressed("r")
    step(4)
    assert.are.same({ "play", "country", 0, true }, log[#log])
    a.quit()
    assert.is_nil(next(owned))
  end)

  for _, phase in ipairs({ "tally", "over", "complete" }) do
    it("advances " .. phase .. " transitions through frozen arena ticks", function()
      local _, log, owned, adapter = harness()
      local a = audio.new({
        tracks = tracks(),
        backend_factory = function()
          return adapter
        end,
      })
      local st = arena.new({
        stage = phase == "complete" and 50 or 1,
        players = 1,
        rules = 3,
        read_stage = levels.read_stage,
        audio = a,
        quit = function() end,
      })
      st:enter()
      for _ = 1, 5 do
        st:tick(H.frame(nil))
      end
      -- Put the app at the real end-of-stage entry point.
      st.world.outcome = phase == "over" and "defeat" or "victory"
      st.world.outcome_tick = st.world.tick
      st:enter_result()
      assert.are.equal(phase, st.phase)
      local frozen = st.world.tick
      local expected = ({ tally = "clear", over = "defeat", complete = "complete" })[phase]
      for _ = 1, 60 do
        st:tick(H.frame(nil))
      end
      assert.are.equal(frozen, st.world.tick)
      assert.are.same({ "stop", expected }, log[#log])
      a.quit()
      assert.is_nil(next(owned))
    end)
  end
end)

describe("G8 staged music and playback pause", function()
  it("starts the warmed stinger once and resumes the same handle at the same age", function()
    local m, log, _, adapter = harness()
    local paused, resumed
    adapter.pause = function(handle)
      paused = handle
      return true
    end
    adapter.resume = function(handle)
      resumed = handle
    end
    music.prepare(m, "classic", true)
    assert.are.same({ { "open", "classic" }, { "open", "intro" } }, log)
    music.stage_start(m, "classic", true)
    assert.are.same({ "play", "intro", 0, false }, log[3])
    ticks(m, 1)
    music.suspend(m, true)
    assert.are.equal(m.active.handle, paused)
    assert.are.equal(1, m.active.age)
    music.suspend(m, false)
    assert.are.equal(paused, resumed)
    ticks(m, 2)
    assert.are.same({ "play", "classic", 0, true }, log[#log])
  end)
end)
