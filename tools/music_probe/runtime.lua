local arena = require("src.app.states.arena")
local audio = require("src.audio")
local backend = require("src.audio.backend_love")
local config = require("config.audio")
local levels = require("tools.lib.levels")
local frame = require("tests.sim.helpers").frame(nil)

local function count(values)
  local size = 0
  for _ in pairs(values) do
    size = size + 1
  end
  return size
end

local function instrument_backend()
  local device = assert(backend.new())
  local log = { live = {}, voices = {}, starts = {}, max_music = 0, max_voices = 0 }
  local open, play_music, play, stop, music_gain =
    device.open_music, device.play_music, device.play, device.stop, device.music_gain
  device.open_music = function(track)
    local handle = open(track)
    assert(handle:getType() == (track.stream and "stream" or "static"))
    assert(not handle:isPlaying())
    log.live[handle] = track
    log.max_music = math.max(log.max_music, count(log.live))
    assert(log.max_music <= 2, "music residency exceeded")
    return handle
  end
  device.play_music = function(source, sample, loop, gain)
    play_music(source, sample, loop, gain)
    local audible_at = source:tell("samples")
    assert(source:isPlaying() and source:isLooping() == loop)
    assert(audible_at >= sample and audible_at <= sample + 2048, "wrong playback offset")
    log.starts[#log.starts + 1] = { track = log.live[source], sample = sample, source = source }
  end
  device.play = function(...)
    local source = play(...)
    log.voices[source] = true
    log.max_voices = math.max(log.max_voices, count(log.voices))
    assert(log.max_voices <= 24, "SFX residency exceeded")
    return source
  end
  device.stop = function(source)
    assert(log.live[source] or log.voices[source], "releasing unknown Source")
    log.live[source], log.voices[source] = nil, nil
    stop(source)
    assert(not pcall(source.isPlaying, source), "Source remains accessible after release")
  end
  device.music_gain = function(source, gain)
    music_gain(source, gain)
    assert(math.abs(source:getVolume() - gain) < 0.00001)
    log.gain = gain
  end
  local quit = device.quit
  device.quit = function()
    quit()
    for _, sources in ipairs({ log.live, log.voices }) do
      for source in pairs(sources) do
        assert(not pcall(source.isPlaying, source), "shutdown retained a Source")
        sources[source] = nil
      end
    end
  end
  return device, log
end

local function controls()
  local app = require("src.app.app")
  local args = require("src.app.args")
  local function press()
    app.keypressed("f12", "f12", false)
  end
  app.devices = { focused = true, keypressed = function() end }
  app.machine = { dispatch = function() end }
  local logs = {}
  local function open()
    local device, log = instrument_backend()
    logs[#logs + 1] = log
    return device
  end
  local opts = args.parse({ "--audio=on", "--music=off" })
  opts.backend_factory = open
  local sound = audio.new(opts)
  app.audio = sound
  sound.signal("stage_start", { env = "classic", fresh = true, players = 1 })
  assert(sound.mode() == "sfx" and #logs == 1 and not next(logs[1].live))
  press()
  assert(sound.mode() == "off")
  press()
  assert(sound.mode() == "all" and #logs == 2)
  assert(logs[2].starts[1].track == config.music.themes.classic)
  press()
  assert(sound.mode() == "sfx" and not next(logs[2].live))
  sound.quit()

  opts = args.parse({ "--audio=off", "--music=on" })
  opts.backend_factory = open
  sound = audio.new(opts)
  assert(sound.mode() == "off" and #logs == 2, "audio-off opened a real backend")
  sound.quit()
  print("Runtime F12 and audio/music flags verified with real production Sources")
end

local function voice_cap()
  local mixer = require("src.audio.mixer")
  local device, log = instrument_backend()
  local playing = device.open_music(config.music.themes.classic)
  device.play_music(playing, 0, true, config.music_gain)
  device.open_music(config.music.themes.countryside)
  local mix = mixer.new(device)
  local function request(cue, key)
    local def = config.cues[cue]
    mixer.request(mix, {
      cue = cue,
      variant = 1,
      group = def.group,
      priority = def.priority,
      pan = 0,
      gain_db = def.gain_db,
      key = key,
    })
  end
  mixer.install(mix, 2)
  mixer.advance(mix, {})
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
      request(row[1], i)
    end
  end
  assert(count(log.voices) == 24 and log.max_music == 2)
  request("hq_destroyed", 22)
  mixer.advance(mix, {})
  assert(count(log.voices) == 24)
  mixer.advance(mix, {})
  assert(count(log.voices) == 24 and log.max_voices == 24)
  device.quit()
  print("Runtime 24-SFX cap verified with two treads, a retiring voice and two music Sources")
end

return function()
  local device, log = instrument_backend()
  local sound = audio.new({
    backend_factory = function()
      return device
    end,
    notice = function(message, detail)
      error(message .. ": " .. tostring(detail))
    end,
  })
  local warm = {}
  for _, name in ipairs(arena.WARM_STEPS) do
    warm[name] = function() end
  end
  local function entry(stage, players)
    sound.signal("stage_start", { players = 0, fresh = true })
    local state = arena.new({
      stage = stage,
      players = players,
      rules = 3,
      read_stage = levels.read_stage,
      audio = sound,
      warm = warm,
      quit = function() end,
    })
    state:enter()
    return state
  end
  local function step(state, ticks)
    for _ = 1, ticks do
      state:tick(frame)
      state:warm_frame()
    end
  end
  local function started(track, sample)
    local last = assert(log.starts[#log.starts])
    assert(last.track == track, "expected " .. track.id .. ", got " .. last.track.id)
    assert(last.sample == (sample or 0), "unexpected start sample for " .. track.id)
    return last.source
  end
  local function result(state, outcome)
    state.world.outcome, state.world.outcome_tick = outcome, state.world.tick
    state.world.events:push({ type = outcome == "victory" and "stage_clear" or "game_over" })
    step(state, 1)
  end
  local tracks = config.music
  local boundaries = {
    { 10, "classic", "countryside" },
    { 20, "countryside", "industrial" },
    { 30, "industrial", "winter" },
    { 40, "winter", "stronghold" },
  }
  for _, boundary in ipairs(boundaries) do
    for players = 1, 2 do
      local n, old, next_env = unpack(boundary)
      local state = entry(n, players)
      started(tracks.stingers[old])
      step(state, 210)
      local original = started(tracks.themes[old])
      result(state, "victory")
      local frozen = state.world.tick
      step(state, 1)
      assert(log.gain > 0 and log.gain < config.music_gain, "clear fade did not advance")
      step(state, 99)
      assert(state.world.tick == frozen and state.phase == "tally")
      started(tracks.tally)
      local prepared
      for handle, track in pairs(log.live) do
        if track == tracks.themes[next_env] then
          prepared = handle
        end
      end
      assert(prepared and not prepared:isPlaying())
      assert(not log.live[original])
      state:keypressed("return")
      assert(state.stage == n + 1 and state.env == next_env)
      started(tracks.stingers[next_env])
      step(state, 210)
      assert(started(tracks.themes[next_env]) == prepared, "prepared theme was not reused")
      print(
        ("Runtime campaign %d→%d (%dP): clear fade, frozen tally, prepare, stinger, theme"):format(
          n,
          n + 1,
          players
        )
      )
    end
  end

  local state = entry(1, 1)
  step(state, 210)
  local theme = started(tracks.themes.classic)
  local bar = tracks.themes.classic.bar_frames
  theme:seek(bar[3] + 4210, "samples")
  state.world.events:push({ type = "extra_life", granted = true, slot = 1 })
  step(state, 5)
  assert(log.gain < config.music_gain * 0.4, "critical SFX did not duck the live theme")
  result(state, "victory")
  step(state, 100)
  state:keypressed("return")
  step(state, 210)
  started(tracks.themes.classic, bar[4])

  result(state, "victory")
  step(state, 100)
  local abandoned
  for source, track in pairs(log.live) do
    if track == tracks.themes.classic then
      abandoned = source
    end
  end
  assert(abandoned and not abandoned:isPlaying())
  state:keypressed("f2")
  assert(not log.live[abandoned], "restart retained prepared stream")
  started(tracks.stingers.classic)
  step(state, 210)
  started(tracks.themes.classic)
  result(state, "defeat")
  step(state, 1)
  assert(log.gain < config.music_gain)
  step(state, 29)
  started(tracks.over)
  assert(state.phase == "over")
  local frozen = state.world.tick
  step(state, 300)
  assert(state.world.tick == frozen and not next(log.live))
  state:keypressed("r")
  step(state, 210)
  started(tracks.themes.classic)

  state = entry(50, 1)
  step(state, 210)
  result(state, "victory")
  step(state, 60)
  started(tracks.complete)
  assert(state.phase == "complete")
  step(state, tracks.complete.ticks)
  assert(not next(log.live))
  sound.quit()
  assert(not next(log.voices))
  local summary = "Runtime resume, restart, defeat, complete and critical duck passed."
  print(summary .. (" Max %d music, %d SFX"):format(log.max_music, log.max_voices))
  controls()
  voice_cap()
end
