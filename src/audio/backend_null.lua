local M = {}

function M.new(record)
  local function event(action, ...)
    if record then
      record(action, ...)
    end
  end
  return {
    play = function(request, gain, loop)
      event("play", request, gain, loop)
      return {}
    end,
    voice = function(handle, gain, pan)
      event("voice", handle, gain, pan)
    end,
    stop = function(handle)
      event("stop", handle)
    end,
    pause = function(handle)
      event("pause", handle)
      return true
    end,
    resume = function(handle)
      event("resume", handle)
    end,
    open_music = function(track)
      event("open_music", track)
      return {}
    end,
    play_music = function(handle, sample, loop, gain)
      event("play_music", handle, sample, loop, gain)
    end,
    music_position = function() end,
    music_gain = function(handle, gain)
      event("music_gain", handle, gain)
    end,
    quit = function()
      event("quit")
    end,
  }
end

return M
