local config = require("config.audio")
local M = {}

local function amp(db)
  return 10 ^ (db / 20)
end

function M.new(backend, trace)
  local slots = {}
  for i = 1, config.voice_cap do
    slots[i] = {}
  end
  return {
    backend = backend,
    slots = slots,
    tick = 0,
    serial = 0,
    players = 0,
    ducks = {},
    trace = trace,
    music_gain = config.master * config.music_gain,
  }
end

local function report(m, action, request, index)
  if m.trace then
    m.trace(action, request, index, m.tick)
  end
end

local function start(m, slot, request, index, loop)
  local active = 0
  for _, other in ipairs(m.slots) do
    if other.live and (not other.live.loop or other.live.gain > 0) then
      active = active + 1
    end
  end
  local def = config.cues[request.cue]
  local density = active > 8 and math.sqrt(8 / active) or 1
  local gain = loop and 0 or amp(request.gain_db) * config.master * config.sfx_gain * density
  m.serial = m.serial + 1
  local handle = m.backend.play(request, gain, loop)
  slot.live = {
    request = request,
    handle = handle,
    gain = gain,
    pan = request.pan,
    serial = m.serial,
    loop = loop,
    until_tick = m.tick + math.ceil(def.length_ms * 60 / 1000),
  }
  report(m, "start", request, index)
  local duck = request.priority == 100 and config.duck.critical
    or request.priority == 80 and request.group == "pickup" and config.duck.pickup
  if duck then
    local previous = m.ducks[duck]
    local age = previous and math.min(duck.attack, m.tick - previous.start) or 0
    m.ducks[duck] =
      { start = m.tick - age, hold_until = m.tick + (duck.hold or slot.live.until_tick - m.tick) }
  end
end

local function stop(m, slot)
  m.backend.stop(slot.live.handle)
  slot.live, slot.retire = nil, nil
end

function M.has_space(m)
  for _, slot in ipairs(m.slots) do
    if not slot.live and not slot.pending then
      return true
    end
  end
  return false
end

function M.release(m, retain_loops)
  for _, slot in ipairs(m.slots) do
    if slot.live and not (retain_loops and slot.live.loop and not slot.retire) then
      stop(m, slot)
    end
    slot.pending = nil
  end
end

function M.suspend(m, paused)
  for _, slot in ipairs(m.slots) do
    local live = slot.live
    if live then
      if paused then
        live.suspended = m.backend.pause(live.handle)
      elseif live.suspended then
        m.backend.resume(live.handle)
        live.suspended = nil
      end
    end
  end
end

function M.refresh(m)
  for _, slot in ipairs(m.slots) do
    local live = slot.live
    if live then
      local fade = slot.retire and slot.retire / config.retire_ticks or 1
      m.backend.voice(live.handle, live.gain * fade, live.pan)
    end
  end
end

local function retire(slot, next_request)
  slot.pending = next_request
  if slot.live and not slot.retire then
    slot.retire = config.retire_ticks
  end
end

function M.install(m, players)
  m.players = players
  for _, slot in ipairs(m.slots) do
    retire(slot)
  end
  m.ducks = {}
  m.music_gain = config.master * config.music_gain
end

-- Slots own one Source at a time. A replacement waits in its victim's
-- slot until the two-tick fade has released the outgoing Source.
function M.request(m, request)
  local free, waiting, same, group, global
  local group_count, same_count = 0, 0
  local function weakest(current, i, req)
    if
      not current
      or req.priority < current.request.priority
      or (
        req.priority == current.request.priority
        and (m.slots[i].live and m.slots[i].live.serial or math.huge) < current.serial
      )
    then
      return {
        index = i,
        request = req,
        serial = (m.slots[i].live and m.slots[i].live.serial or math.huge),
      }
    end
    return current
  end
  for i = 3, #m.slots do
    local slot = m.slots[i]
    if not (slot.live or slot.pending) then
      free = free or i
    else
      if slot.retire and not slot.pending then
        waiting = waiting or i
      end
      local current = slot.pending or (slot.live and not slot.retire and slot.live.request)
      if current then
        local eligible = current.priority < request.priority
          or (not slot.pending and current.priority == request.priority)
        if current.group == request.group then
          group_count = group_count + 1
          if eligible then
            group = weakest(group, i, current)
          end
        end
        if current.cue == request.cue then
          same_count = same_count + 1
          if eligible then
            same = weakest(same, i, current)
          end
        end
        if eligible then
          global = weakest(global, i, current)
        end
      end
    end
  end
  local cue_cap = config.cues[request.cue].pool
  local victim
  if same_count >= cue_cap then
    victim = same
  elseif group_count >= config.group_caps[request.group] then
    victim = group
  elseif not free and waiting then
    m.slots[waiting].pending = request
    report(m, "wait", request, waiting)
    return
  elseif not free then
    victim = global
  elseif free then
    -- A retiring Source can still occupy a physical group voice.
    local physical = 0
    for _, slot in ipairs(m.slots) do
      if slot.live and slot.live.request.group == request.group then
        physical = physical + 1
      end
    end
    local cap = config.group_caps[request.group]
    if physical >= cap then
      m.slots[free].pending = request
      report(m, "wait", request, free)
    else
      start(m, m.slots[free], request, free, false)
    end
    return
  end
  if victim then
    retire(m.slots[victim.index], request)
    report(m, "steal", request, victim.index)
  else
    report(m, "drop", request)
  end
end

local function duck_gain(m)
  local db = 0
  for _, shape in ipairs({ config.duck.critical, config.duck.pickup }) do
    local duck = m.ducks[shape]
    if duck then
      local attack = math.min(1, (m.tick - duck.start) / shape.attack)
      local release = math.max(0, (m.tick - duck.hold_until) / shape.release)
      db = math.min(db, shape.db * math.max(0, attack - release))
    end
  end
  return config.master * config.music_gain * amp(db)
end

function M.advance(m, loops)
  m.tick = m.tick + 1
  local occupied = {}
  for _, slot in ipairs(m.slots) do
    local live = slot.live
    if slot.retire then
      slot.retire = slot.retire - 1
      m.backend.voice(live.handle, live.gain * slot.retire / config.retire_ticks, live.pan)
      if slot.retire == 0 then
        stop(m, slot)
      end
    elseif live and not live.loop and m.tick >= live.until_tick then
      stop(m, slot)
    end
    if slot.live then
      local group = slot.live.request.group
      occupied[group] = (occupied[group] or 0) + 1
    end
  end
  for i, slot in ipairs(m.slots) do
    local pending = slot.pending
    if
      pending
      and not slot.live
      and (occupied[pending.group] or 0) < config.group_caps[pending.group]
    then
      slot.pending = nil
      start(m, slot, pending, i, false)
      occupied[pending.group] = (occupied[pending.group] or 0) + 1
    end
  end
  for i = 1, m.players do
    local slot, movement = m.slots[i], loops[i]
    if not slot.live then
      local def = config.cues.tread_loop
      start(m, slot, {
        cue = "tread_loop",
        variant = 1,
        priority = def.priority,
        group = def.group,
        pan = movement and movement.pan or 0,
        gain_db = def.gain_db,
        key = i,
      }, i, true)
    end
    if not slot.retire then
      local live = slot.live
      local max_gain = config.master * config.sfx_gain * amp(live.request.gain_db)
      if movement and movement.moving then
        live.gain = math.min(max_gain, live.gain + max_gain / config.tread_attack)
      else
        live.gain = math.max(0, live.gain - max_gain / config.tread_release)
      end
      live.pan = movement and movement.pan or live.pan
      m.backend.voice(live.handle, live.gain, live.pan)
    end
  end
  m.music_gain = duck_gain(m)
end

return M
