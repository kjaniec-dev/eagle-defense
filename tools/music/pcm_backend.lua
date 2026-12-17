-- Preview backend. The app supplies all voices, bus gains, duck envelopes,
-- and sequencing. Equal-power panning and the output clock are offline.
local null = require("src.audio.backend_null")
local wav = require("tools.audio_lib.wav")
local M = { per_tick = wav.rate / 60 }
local peak_ceiling = math.floor(32768 * 10 ^ (-1 / 20))

local function sample(pcm, at)
  local lo, hi = pcm:byte(at, at + 1)
  local value = lo + 256 * hi
  return value >= 32768 and value - 65536 or value
end

function M.new(sfx, music)
  local device, voices = null.new(), {}
  local function pan(gain, position)
    local angle = (position + 1) * math.pi / 4
    return gain * math.cos(angle), gain * math.sin(angle)
  end
  device.play = function(request, gain, loop)
    local l, r = pan(gain, request.pan)
    local handle = {
      pcm = sfx[request.cue][request.variant],
      index = 1,
      loop = loop,
      l = l,
      r = r,
      to_l = l,
      to_r = r,
    }
    voices[#voices + 1] = handle
    return handle
  end
  device.voice = function(h, gain, position)
    h.to_l, h.to_r = pan(gain, position)
  end
  device.stop = function(h)
    for i, current in ipairs(voices) do
      if current == h then
        table.remove(voices, i)
        return
      end
    end
  end
  device.open_music = function(track)
    return { stereo = assert(music(track)), id = track.id }
  end
  device.play_music = function(h, at, loop, gain)
    h.index, h.loop, h.l, h.r, h.to_l, h.to_r = at * 4 + 1, loop, gain, gain, gain, gain
    voices[#voices + 1] = h
  end
  device.music_gain = function(h, gain)
    h.to_l, h.to_r = gain, gain
  end
  device.music_position = function(h)
    return (h.index - 1) / 4
  end
  device.quit = function()
    voices = {}
  end

  local stats = { peak = 0, music_frames = 0, min_theme_gain = 1 }
  local function render_tick(out)
    for frame = 1, M.per_tick do
      local l, r = 0, 0
      local t = frame / M.per_tick
      for _, voice in ipairs(voices) do
        local i = voice.index
        local x, y
        if voice.stereo and i <= #voice.stereo then
          x, y = sample(voice.stereo, i), sample(voice.stereo, i + 2)
          i = i + 4
          if out and voice.loop then
            stats.music_frames = stats.music_frames + 1
            stats.min_theme_gain = math.min(stats.min_theme_gain, voice.to_l)
          end
          voice.index = voice.loop and i > #voice.stereo and 1 or i
        elseif voice.pcm then
          x = voice.pcm[i]
          y = x
          if x then
            i = i + 1
            voice.index = voice.loop and i > #voice.pcm and 1 or i
          end
        end
        if x and out then
          l = l + x * (voice.l + (voice.to_l - voice.l) * t)
          r = r + y * (voice.r + (voice.to_r - voice.r) * t)
        end
      end
      if out then
        l, r = math.floor(l + 0.5), math.floor(r + 0.5)
        stats.peak = math.max(stats.peak, math.abs(l), math.abs(r))
        assert(
          stats.peak <= peak_ceiling,
          ("raw runtime-policy mix exceeds -1 dBFS (%d PCM units)"):format(stats.peak)
        )
        out[#out + 1], out[#out + 2] = l, r
      end
    end
    for _, voice in ipairs(voices) do
      voice.l, voice.r = voice.to_l, voice.to_r
    end
  end
  return device, render_tick, stats
end

return M
