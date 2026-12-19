-- Thin LÖVE adapter: records digital input events in chronological order,
-- polls held state, and produces the raw snapshot consumed by
-- input/mapper.lua (see that file for the ordering and latching rules).
--
-- * Keyboard auto-repeat events are ignored. A repeat is not a new press.
-- * Unbound keys are not recorded.
-- * Gamepads belong to slots by OBJECT identity, not by list position
--   (input/slots.lua, G6_PLAN §7, §17): the first pad of a session drives
--   P1, the next P2; an unplugged pad keeps its slot reserved; a spare pad
--   claims a vacant slot by pressing fire; every (re)attached pad is
--   neutral-first. The mapper is not involved in any of it.
-- * Focus (C2): while the window is unfocused nothing is recorded and the
--   snapshot is empty; on return every key already held is suppressed until
--   it is seen up, so a held key causes no phantom press.

local mapper = require("src.input.mapper")
local slots_mod = require("src.input.slots")

local M = {}

local Devices = {}
Devices.__index = Devices

local function bind_keys(self, bindings)
  self.bindings = bindings
  self.keys = mapper.bound_keys(bindings)
  self.bound = {}
  for _, key in ipairs(self.keys) do
    self.bound[key] = true
  end
end

function M.new(bindings)
  local self = setmetatable({}, Devices)
  self.events = {}
  self.focused = true
  self.suppressed = {}
  self.slots = slots_mod.new(bindings)
  bind_keys(self, bindings)
  for _, js in ipairs(love.joystick.getJoysticks()) do
    self:joystick_added(js)
  end
  return self
end

function Devices:rebase()
  self.events = {}
  self.suppressed = {}
  self.slots:reset()
  for _, key in ipairs(self.keys) do
    if love.keyboard.isDown(key) then
      self.suppressed[key] = true
    end
  end
end

function Devices:configure(bindings)
  bind_keys(self, bindings)
  self.slots:configure(bindings)
  self:rebase()
end

function Devices:assign(players, roles)
  local ok, err = self.slots:assign(players, roles)
  if ok then
    self:rebase()
  end
  return ok, err
end

local function push(self, ev)
  self.events[#self.events + 1] = ev
end

function Devices:keypressed(key, _scancode, isrepeat)
  if isrepeat or not self.focused or not self.bound[key] then
    return
  end
  if self.strict_neutral and self.suppressed[key] then
    return
  end
  -- a fresh press of a key that was held through a focus change is real
  self.suppressed[key] = nil
  push(self, { kind = "press", device = "key", name = key })
end

function Devices:keyreleased(key)
  if not self.focused or not self.bound[key] then
    return
  end
  if self.suppressed[key] then
    self.suppressed[key] = nil
    return
  end
  push(self, { kind = "release", device = "key", name = key })
end

function Devices:gamepadpressed(js, button)
  if self.focused then
    local ev = self.slots:button(js, "press", button)
    if ev then
      push(self, ev)
    end
  end
end

function Devices:gamepadreleased(js, button)
  if self.focused then
    local ev = self.slots:button(js, "release", button)
    if ev then
      push(self, ev)
    end
  end
end

function Devices:joystick_added(js)
  self.slots:add(js)
end

function Devices:joystick_removed(js)
  self.slots:remove(js)
end

-- C2: the window gained or lost focus. Losing it discards every pending
-- event, quarantines every pad and clears the keyboard queue; regaining it
-- suppresses every key that is down at that moment.
function Devices:focus(flag)
  flag = flag and true or false
  if flag == self.focused then
    return
  end
  self.focused = flag
  self.events = {}
  self.slots:reset()
  if flag then
    self.suppressed = {}
    for _, k in ipairs(self.keys) do
      if love.keyboard.isDown(k) then
        self.suppressed[k] = true
      end
    end
  else
    self.suppressed = {}
  end
end

-- C1: the number of participating players (1 or 2).
function Devices:set_players(n)
  self.slots:set_players(n)
end

function Devices:take_notices()
  return self.slots:take_notices()
end

function Devices:status()
  return self.slots:status()
end

-- Builds the raw snapshot for one tick and clears the event log.
function Devices:sample()
  if not self.focused then
    self.events = {}
    return { keys = {}, pads = {}, events = {} }
  end
  local keys = {}
  for _, k in ipairs(self.keys) do
    if love.keyboard.isDown(k) then
      if not self.suppressed[k] then
        keys[k] = true
      end
    else
      self.suppressed[k] = nil
    end
  end

  -- one chronological log for keys and pads (last pressed wins across both);
  -- a pad event survives only while its pad still owns the slot
  local events = {}
  for _, ev in ipairs(self.events) do
    if not ev.rec then
      events[#events + 1] = ev
    elseif self.slots:deliverable(ev) then
      events[#events + 1] = { kind = ev.kind, device = "pad", player = ev.player, name = ev.name }
    end
  end
  self.events = {}
  return { keys = keys, pads = self.slots:sample(), events = events }
end

return M
