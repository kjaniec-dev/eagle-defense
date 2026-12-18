local mapper = require("src.input.mapper")
local config = require("config.settings")
local stick = require("config.bindings").stick
local M = {}
local Input = {}
Input.__index = Input

local keys = {
  up = "up",
  down = "down",
  left = "left",
  right = "right",
  ["return"] = "confirm",
  space = "confirm",
  escape = "back",
  tab = "section",
}
local buttons = {
  dpup = "up",
  dpdown = "down",
  dpleft = "left",
  dpright = "right",
  a = "confirm",
  b = "back",
}
local directions = { up = true, down = true, left = true, right = true }

function M.new(key_down)
  return setmetatable({
    key_down = key_down,
    events = {},
    pads = {},
    keys_held = {},
    blocked_keys = {},
    time = 0,
    source = "keyboard",
    focused = true,
  }, Input)
end

function Input:reset(pads)
  self.events, self.keys_held, self.blocked_keys, self.repeat_action = {}, {}, {}, nil
  for key in pairs(keys) do
    self.blocked_keys[key] = self.key_down(key) or nil
  end
  for pad in pairs(self.pads) do
    self.pads[pad] = nil
  end
  for _, pad in ipairs(pads) do
    self.pads[pad] = { blocked = true }
  end
end

function Input:key(key, down)
  if not down then
    self.keys_held[key], self.blocked_keys[key] = nil, nil
  elseif self.focused and not self.keys_held[key] and not self.blocked_keys[key] then
    self.keys_held[key] = true
    self.events[#self.events + 1] = { source = "keyboard", name = key, action = keys[key] }
  end
end

function Input:button(pad, name, down)
  local rec = self.pads[pad]
  if not rec then
    return
  end
  if not down then
    rec[name] = nil
  elseif self.focused and not rec.blocked and not rec[name] then
    rec[name] = true
    self.events[#self.events + 1] =
      { source = "gamepad", pad = pad, name = name, action = buttons[name] }
  end
end

local function neutral(pad)
  for _, button in ipairs(config.buttons) do
    if pad:isGamepadDown(button) then
      return false
    end
  end
  return true
end

local function held(self, event)
  if not event.pad then
    return self.keys_held[event.name] and self.key_down(event.name)
  end
  local rec = self.pads[event.pad]
  if rec and not rec.blocked then
    if event.name == "stick" then
      return rec.stick == event.action
    end
    return event.pad:isGamepadDown(event.name)
  end
end

-- Returns at most one action. Edges all belong to the current context;
-- the caller drops the remaining edges when switching to another screen.
function Input:sample(dt, pads, owners, capture)
  self.time = self.time + dt
  if not self.focused then
    return nil
  end
  for key in pairs(self.blocked_keys) do
    if not self.key_down(key) then
      self.blocked_keys[key] = nil
    end
  end
  for _, pad in ipairs(pads) do
    local rec = self.pads[pad] or { blocked = true }
    self.pads[pad] = rec
    if pad:isConnected() then
      local dir = mapper.stick_direction(
        pad:getGamepadAxis("leftx"),
        pad:getGamepadAxis("lefty"),
        rec.stick,
        stick
      )
      if rec.blocked then
        rec.blocked = dir ~= nil or not neutral(pad)
      elseif dir and dir ~= rec.stick then
        self.events[#self.events + 1] =
          { source = "gamepad", pad = pad, name = "stick", action = dir }
      end
      rec.stick = dir
    end
  end

  local events = self.events
  self.events = {}
  for _, event in ipairs(events) do
    local active = not event.pad or self.pads[event.pad] and event.pad:isConnected()
    if active and (capture or event.action) then
      self.source = event.source
      if event.pad then
        event.owner = owners[1] == event.pad and 1 or owners[2] == event.pad and 2 or nil
      end
      if not capture and directions[event.action] then
        self.repeat_action, self.repeat_at = event, self.time + 0.3
      else
        self.repeat_action = nil
      end
      return event
    end
  end
  local event = self.repeat_action
  if event and not held(self, event) then
    self.repeat_action = nil
  elseif event and not capture and self.time >= self.repeat_at then
    self.repeat_at = self.time + 0.1
    return event
  end
end

function Input:removed(pad)
  self.pads[pad] = nil
end

return M
