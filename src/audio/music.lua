local config = require("config.audio")
local M = {}

function M.new(backend, tracks)
  return { backend = backend, tracks = tracks, enabled = true, phase = "idle", resume = {} }
end

local function release(m)
  if m.active then
    m.backend.stop(m.active.handle)
    m.active = nil
  end
  m.fade = nil
end

function M.discard(m)
  if m.prepared then
    m.backend.stop(m.prepared.handle)
    if m.prepared.stinger then
      m.backend.stop(m.prepared.stinger)
    end
    m.prepared = nil
  end
end

function M.prepare(m, env, warm_stinger)
  if m.prepared and m.prepared.env == env then
    return
  end
  M.discard(m)
  local track = m.tracks.themes[env]
  if m.enabled and track then
    m.prepared = { env = env, handle = m.backend.open_music(track) }
    if warm_stinger and m.tracks.stingers[env] then
      m.prepared.stinger = m.backend.open_music(m.tracks.stingers[env])
    end
  end
end

local function play(m, kind, track, gain, sample)
  release(m)
  if not (m.enabled and track) then
    return
  end
  local handle
  if kind == "theme" and m.prepared and m.prepared.env == m.env then
    handle = m.prepared.handle
    if m.prepared.stinger then
      m.backend.stop(m.prepared.stinger)
    end
    m.prepared = nil
  elseif kind == "stinger" and m.prepared and m.prepared.env == m.env and m.prepared.stinger then
    handle, m.prepared.stinger = m.prepared.stinger, nil
  else
    handle = m.backend.open_music(track)
  end
  m.active = { handle = handle, kind = kind, track = track, age = 0, sample = sample or 0 }
  m.backend.play_music(handle, sample or 0, kind == "theme", gain)
end

local function theme(m)
  local track = m.tracks.themes[m.env]
  play(m, "theme", track, m.gain, m.start_sample)
end

local function enter(m, phase)
  if phase == "start" then
    play(m, "stinger", m.tracks.stingers[m.env], config.master * config.music_gain)
    if not m.active then
      theme(m)
    end
  else
    play(m, phase, m.tracks[phase], config.master * config.music_gain)
  end
end

local function fade(m, ticks, after)
  if m.active then
    local level = m.fade and m.fade.level * m.fade.left / m.fade.total or 1
    m.fade = { total = ticks, left = ticks, after = after, level = level }
  elseif after then
    enter(m, after)
  end
end

function M.stage_start(m, env, fresh)
  local same = env and env == m.env
  m.phase, m.start_sample = "play", same and not fresh and (m.resume[env] or 0) or 0
  if fresh then
    m.resume = {}
  end
  if m.prepared and m.prepared.env ~= env then
    M.discard(m)
  end
  if not env then
    release(m)
  elseif not same and m.active and m.active.kind == "theme" then
    fade(m, 20, "start")
  else
    m.env = env
    enter(m, "start")
  end
  m.env = env
end

function M.outcome(m, kind)
  if kind == "stage_clear" and m.active and m.active.kind == "theme" then
    m.active.save_resume = m.env
  end
  fade(m, kind == "stage_clear" and 60 or 30)
end

function M.result(m, phase)
  m.phase = phase
  if m.active and m.active.kind == "theme" then
    fade(m, math.min(phase == "tally" and 10 or 30, m.fade and m.fade.left or 30), phase)
  else
    enter(m, phase)
  end
end

function M.enable(m, enabled)
  if m.enabled == enabled then
    return
  end
  m.enabled = enabled
  if not enabled then
    release(m)
    M.discard(m)
  elseif m.env and m.phase == "play" then
    theme(m)
  end
end

local function next_bar(current, position)
  local track = current.track
  position = position % track.samples
  for _, start in ipairs(track.bar_frames) do
    if start > position then
      return start
    end
  end
  return 0
end

function M.advance(m, gain)
  m.gain = gain
  local current = m.active
  if not current then
    return
  end
  current.age = current.age + 1
  if m.fade then
    local f = m.fade
    f.left = f.left - 1
    local bus = current.kind == "theme" and gain or config.master * config.music_gain
    m.backend.music_gain(current.handle, bus * f.level * f.left / f.total)
    if f.left == 0 then
      if current.save_resume then
        local position = m.backend.music_position and m.backend.music_position(current.handle)
        position = position or current.sample + current.age * 735
        m.resume[current.save_resume] = next_bar(current, position)
      end
      release(m)
      if f.after then
        enter(m, f.after)
      end
    end
  elseif current.kind == "theme" then
    m.backend.music_gain(current.handle, gain)
  elseif current.age >= current.track.ticks then
    release(m)
    if current.kind == "stinger" then
      theme(m)
    end
  end
end

function M.suspend(m, paused)
  local current = m.active
  if current then
    if paused then
      current.suspended = m.backend.pause(current.handle)
    elseif current.suspended then
      m.backend.resume(current.handle)
      current.suspended = nil
    end
  end
end

function M.refresh(m)
  local current = m.active
  if current then
    local bus = current.kind == "theme" and m.gain or config.master * config.music_gain
    local f = m.fade
    m.backend.music_gain(current.handle, f and bus * f.level * f.left / f.total or bus)
  end
end

function M.quit(m)
  release(m)
  M.discard(m)
  m.phase, m.env, m.resume = "idle", nil, {}
end

return M
