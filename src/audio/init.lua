local config = require("config.audio")
local cues = require("src.audio.cues")
local mixer = require("src.audio.mixer")
local music = require("src.audio.music")
local real = require("src.audio.backend_love")
local null = require("src.audio.backend_null")

local M = {}

function M.new(opts)
  opts = opts or {}
  local silent = null.new()
  local device, failed
  local requested = opts.audio == false and "off" or opts.music == false and "sfx" or "all"
  local factory = opts.backend_factory or real.new
  local api = {}
  local music_state
  local function unavailable(reason, detail)
    if device then
      device.quit()
      device = nil
    end
    failed = reason
    if opts.notice then
      opts.notice("AUDIO OFF: " .. reason, detail)
    end
  end
  local function open()
    if not device and not failed then
      local reason, detail
      device, reason, detail = factory()
      if not device then
        unavailable(reason or "DEVICE UNAVAILABLE", detail)
      end
    end
  end
  local function call(method, ...)
    local backend = requested ~= "off" and device
    if backend and backend[method] then
      local ok, value = pcall(backend[method], ...)
      if ok then
        return value
      end
      unavailable("DEVICE FAILURE", value)
    end
    return silent[method](...)
  end
  local backend = {}
  for _, name in ipairs({
    "stop",
    "open_music",
    "pause",
    "resume",
    "music_position",
  }) do
    backend[name] = function(...)
      return call(name, ...)
    end
  end
  local sfx_level, music_level = 1, 1
  function backend.play(request, gain, loop)
    return call("play", request, gain * sfx_level, loop)
  end
  function backend.voice(handle, gain, pan)
    call("voice", handle, gain * sfx_level, pan)
  end
  function backend.play_music(handle, sample, loop, gain)
    call("play_music", handle, sample, loop, gain * music_level)
  end
  function backend.music_gain(handle, gain)
    call("music_gain", handle, gain * music_level)
  end
  local mix = mixer.new(backend, opts.trace)
  music_state = music.new(backend, opts.tracks or config.music)
  music_state.gain = mix.music_gain
  local cue_state, frozen, closed = cues.new(), false, false
  local paused, feedback
  local feedback_request = { cue = "hit_bound", variant = 1, pan = 0 }
  if requested ~= "off" then
    open()
  end
  music.enable(music_state, requested == "all" and not failed)
  function api.mode()
    return failed and "off" or requested
  end
  function api.status()
    if failed then
      return "AUDIO OFF: " .. failed
    elseif requested == "off" then
      return "AUDIO OFF"
    elseif requested == "sfx" then
      return "AUDIO SFX ONLY"
    end
  end
  function api.cycle()
    if closed or failed then
      return
    end
    local next_mode = ({ all = "sfx", sfx = "off", off = "all" })[requested]
    if next_mode == "off" then
      music.enable(music_state, false)
      if device then
        device.quit()
        device = nil
      end
    end
    if (requested == "off") ~= (next_mode == "off") then
      -- Logical requests are preserved across the toggle. Current sounds
      -- are discontinued and the loops start again from silence.
      mix = mixer.new(backend, opts.trace)
      mix.players = api.players or 0
    end
    requested = next_mode
    if requested ~= "off" then
      open()
    end
    music.enable(music_state, requested == "all" and not failed)
  end
  function api.signal(name, data)
    if name == "stage_start" then
      if paused then
        mixer.release(mix)
        paused = false
      end
      api.players = data.players
      cue_state, frozen = cues.new(data.world), false
      mixer.install(mix, data.players)
      music.stage_start(music_state, data.env, data.fresh)
    else
      frozen = true
      music.result(music_state, name)
    end
  end
  function api.prepare(env, warm_stinger)
    music.prepare(music_state, env, warm_stinger)
  end
  function api.discard()
    music.discard(music_state)
  end
  function api.events(events, world)
    if closed or paused then
      return
    end
    local requests, loops = cues.map(cue_state, events, world, frozen)
    mixer.advance(mix, loops)
    for _, request in ipairs(requests) do
      if opts.request then
        opts.request(request)
      end
      mixer.request(mix, request)
    end
    music.advance(music_state, mix.music_gain)
    for _, event in ipairs(events) do
      if event.type == "stage_clear" or event.type == "game_over" then
        music.outcome(music_state, event.type)
      end
    end
    if failed and music_state.enabled then
      music.enable(music_state, false)
    end
    return requests
  end
  local function clear_feedback()
    if feedback then
      backend.stop(feedback)
      feedback = nil
    end
  end
  function api.feedback(confirm)
    clear_feedback()
    if device and sfx_level > 0 and mixer.has_space(mix) then
      feedback = backend.play(feedback_request, confirm and 0.22 or 0.12, false)
    end
  end
  function api.volume(master, music_volume, sfx)
    sfx_level, music_level = master * sfx / 10000, master * music_volume / 10000
    clear_feedback()
    mixer.refresh(mix)
    music.refresh(music_state)
  end
  function api.suspend(value)
    if paused == value then
      return
    end
    paused = value
    if value then
      clear_feedback()
      mixer.release(mix, true)
    end
    mixer.suspend(mix, value)
    music.suspend(music_state, value)
  end
  function api.leave()
    clear_feedback()
    mixer.release(mix)
    music.quit(music_state)
    paused = false
  end
  function api.focus(_)
    -- Gameplay continues with neutral input, so audio keeps its tick clock.
  end
  function api.quit()
    if not closed then
      closed = true
      music.quit(music_state)
      if device then
        device.quit()
        device = nil
      end
    end
  end
  return api
end

return M
