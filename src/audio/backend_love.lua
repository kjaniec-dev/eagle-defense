local config = require("config.audio")
local M = {}

-- Static sample data is preloaded. A LÖVE static Source binds permanently
-- to its sample, so only occupied voice slots own Sources.
function M.new()
  if not (love and love.audio and love.sound) then
    return nil, "MODULE UNAVAILABLE"
  end
  local decoded, sources = {}, {}
  local function own(source)
    sources[source] = true
    return source
  end
  local function stop(source)
    if sources[source] then
      source:stop()
      source:release()
      sources[source] = nil
    end
  end
  local function quit()
    for source in pairs(sources) do
      pcall(source.stop, source)
      pcall(source.release, source)
      sources[source] = nil
    end
    for path, data in pairs(decoded) do
      pcall(data.release, data)
      decoded[path] = nil
    end
  end
  local ok, err = pcall(function()
    love.audio.setDistanceModel("none")
    for _, cue in ipairs(config.order) do
      for i = 1, config.cues[cue].variants do
        local path = config.asset(cue, i)
        local data = love.sound.newSoundData(path)
        decoded[path] = data
        assert(data:getChannelCount() == 1, "expected mono SFX")
      end
    end
  end)
  if not ok then
    quit()
    return nil, "SFX LOAD FAILED", err
  end
  local function voice(source, gain, pan)
    local angle = pan * math.pi / 2
    source:setPosition(math.sin(angle), 0, -math.cos(angle))
    source:setVolume(gain)
  end

  return {
    play = function(request, gain, loop)
      local data = decoded[config.asset(request.cue, request.variant)]
      local source = own(assert(love.audio.newSource(data)))
      source:setRelative(true)
      source:setLooping(loop)
      voice(source, gain, request.pan)
      assert(source:play(), "SFX Source failed to start")
      return source
    end,
    voice = voice,
    stop = stop,
    pause = function(source)
      if source:isPlaying() then
        source:pause()
        return true
      end
      return false
    end,
    resume = function(source)
      assert(source:play(), "Source failed to resume")
    end,
    open_music = function(track)
      return own(assert(love.audio.newSource(track.path, track.stream and "stream" or "static")))
    end,
    play_music = function(source, sample, loop, gain)
      source:setLooping(loop)
      source:setVolume(gain)
      if sample > 0 then
        source:seek(sample, "samples")
      end
      assert(source:play(), "music Source failed to start")
    end,
    music_position = function(source)
      return source:tell("samples")
    end,
    music_gain = function(source, gain)
      source:setVolume(gain)
    end,
    quit = quit,
  }
end

return M
