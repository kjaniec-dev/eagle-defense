-- Controller slot ownership (G6_PLAN §7.2, §17.2-§17.4). Pure Lua: it takes
-- abstract pad objects (anything with isGamepad / isConnected /
-- isGamepadDown / getGamepadAxis and a stable identity), so busted drives it
-- with mocks and no `love` is needed. The LÖVE adapter is input/devices.lua.
--
-- Ownership is keyed by the Joystick OBJECT, never by its list position, so
-- an unplugged pad never shifts the other player. A pad is in one of three
-- states:
--   unassigned   a spare. Only its fire button counts, and only once it has
--                read neutral (armed): pressing it claims a vacant slot
--   quarantined  owns (or just claimed) a slot but contributes nothing until
--                one sample finds every bound button up and the stick inside
--                the dead zone
--   active       contributes its events and its polled state to its slot
--
-- Nothing here reaches the simulation, the hash or a replay: the outcome is
-- the same raw snapshot shape input/mapper.lua always consumed, with
-- `pads[slot]` absent when no active pad owns the slot.
--
-- Identical-model limitation (recorded, not solved): LÖVE re-uses a
-- disconnected Joystick object whose GUID equals the new device's GUID and
-- the GUID names a model, not a unit. Two identical pads re-plugged in the
-- opposite order may come back swapped; no API can tell them apart.

local mapper = require("src.input.mapper")

local M = {}

M.SLOTS = mapper.PLAYERS

local Slots = {}
Slots.__index = Slots

function M.new(bindings, opts)
  opts = opts or {}
  local self = setmetatable({}, Slots)
  self.players = opts.players or M.SLOTS
  self.owner = {} -- [slot] = pad object that owns it (kept while detached)
  self.recs = {} -- attached pads in attach order: { pad, state, slot, ... }
  self.by_pad = {}
  self.unsupported = {}
  self.notices = {}
  self.next_spare = 0
  self:configure(bindings)
  return self
end

function Slots:configure(bindings)
  self.bindings = bindings
  local seen, names = {}, {}
  self.fire = {}
  for slot = 1, M.SLOTS do
    local actions = mapper.pad_bindings(bindings, slot)
    self.fire[slot] = {}
    for _, list in pairs(actions) do
      for _, button in ipairs(list) do
        if not seen[button] then
          seen[button] = true
          names[#names + 1] = button
        end
      end
    end
    for _, button in ipairs(actions.fire or {}) do
      self.fire[slot][button] = true
    end
  end
  table.sort(names)
  self.buttons = names
  self:reset()
end

local function notice(self, text)
  self.notices[#self.notices + 1] = text
end

local function attached(self, pad)
  return self.by_pad[pad] ~= nil
end

local function bump(rec)
  rec.epoch = rec.epoch + 1
end

-- A slot that a spare may claim: participating, and its owner (if any) is
-- not attached.
local function vacant_slot(self)
  for s = 1, self.players do
    local o = self.owner[s]
    if o == nil or not attached(self, o) then
      return s
    end
  end
  return nil
end

local function never_owned_slot(self)
  for s = 1, self.players do
    if self.owner[s] == nil then
      return s
    end
  end
  return nil
end

local function make_spare(self, rec)
  rec.state, rec.slot, rec.armed, rec.restored = "unassigned", nil, false, false
  self.next_spare = self.next_spare + 1
  rec.number = self.next_spare
  bump(rec)
end

-- A pad reading neutral: every bound button up, the stick in the dead zone.
local function neutral(self, pad)
  if not pad:isConnected() then
    return false
  end
  for _, b in ipairs(self.buttons) do
    if pad:isGamepadDown(b) then
      return false
    end
  end
  local x, y = pad:getGamepadAxis("leftx"), pad:getGamepadAxis("lefty")
  return mapper.stick_direction(x, y, nil, self.bindings.stick) == nil
end

-- R1-R4: a Joystick was connected (or announced again at start-up).
function Slots:add(pad)
  if attached(self, pad) then
    return
  end
  if not pad:isGamepad() then
    self.unsupported[pad] = true
    notice(self, "UNSUPPORTED PAD")
    return
  end
  local rec = { pad = pad, epoch = 0, state = "unassigned", armed = false, number = 0 }
  self.recs[#self.recs + 1] = rec
  self.by_pad[pad] = rec
  for s = 1, self.players do
    if self.owner[s] == pad then -- R2: the owner returns to its own slot
      rec.state, rec.slot, rec.restored = "quarantined", s, true
      return
    end
  end
  local free = never_owned_slot(self) -- R3: the first pad of an empty slot
  if free then
    self.owner[free] = pad
    rec.state, rec.slot = "quarantined", free
    return
  end
  make_spare(self, rec) -- R4
  notice(self, ("PAD %d SPARE: PRESS FIRE TO JOIN"):format(rec.number))
end

-- R5: a Joystick was disconnected. Its slot stays reserved for it.
function Slots:remove(pad)
  self.unsupported[pad] = nil
  local rec = self.by_pad[pad]
  if not rec then
    return
  end
  bump(rec)
  self.by_pad[pad] = nil
  for i = #self.recs, 1, -1 do
    if self.recs[i] == rec then
      table.remove(self.recs, i)
    end
  end
  if rec.slot and self.owner[rec.slot] == pad then
    notice(self, ("P%d PAD LOST"):format(rec.slot))
  end
  rec.state, rec.slot = "detached", nil
end

-- A gamepad button changed. Returns the event to record (the adapter keeps
-- it in its chronological log and asks `deliverable` at sampling time) for an
-- active owner, else nil: a spare's fire press claims a vacant slot and is
-- consumed, everything of a quarantined pad is dropped.
function Slots:button(pad, kind, name)
  local rec = self.by_pad[pad]
  if not rec then
    return nil
  end
  if rec.state == "active" then
    return {
      kind = kind,
      device = "pad",
      player = rec.slot,
      name = name,
      rec = rec,
      epoch = rec.epoch,
    }
  elseif rec.state == "unassigned" and rec.armed and kind == "press" then
    local s = vacant_slot(self)
    if s and self.fire[s][name] then
      local previous = self.owner[s]
      self.owner[s] = pad
      rec.state, rec.slot, rec.restored = "quarantined", s, false
      rec.warned = false
      bump(rec)
      if previous and attached(self, previous) then
        -- cannot happen (a vacant slot's owner is detached); kept for clarity
        make_spare(self, self.by_pad[previous])
      end
      notice(self, ("P%d PAD JOINED"):format(s))
    end
  end
  return nil
end

-- Whether a recorded pad event may still be delivered: its pad is still the
-- attached, active owner of the slot and nothing (detach, re-attach, claim,
-- focus loss, count change) has bumped the epoch since.
function Slots:deliverable(ev)
  local rec = ev.rec
  return rec.state == "active"
    and rec.epoch == ev.epoch
    and self.by_pad[rec.pad] == rec
    and self.owner[rec.slot] == rec.pad
end

-- C2: window focus lost. Every queued pad event is dropped and every pad is
-- quarantined; spares must read neutral again before they may claim.
function Slots:reset()
  for _, rec in ipairs(self.recs) do
    bump(rec)
    rec.warned = false
    if rec.state == "active" then
      rec.state = "quarantined"
    elseif rec.state == "unassigned" then
      rec.armed = false
    end
  end
end

-- C1: the number of participating players changed (1 or 2).
function Slots:set_players(n)
  n = n == 1 and 1 or 2
  if n == self.players then
    return
  end
  self:reset()
  if n < self.players then
    for s = n + 1, self.players do
      local o = self.owner[s]
      self.owner[s] = nil
      local rec = o and self.by_pad[o]
      if rec then
        make_spare(self, rec)
        notice(self, ("PAD %d SPARE: PRESS FIRE TO JOIN"):format(rec.number))
      end
    end
  end
  self.players = n
end

-- Apply both requested roles together. False selects keyboard; a detached
-- reservation can be retained only by its existing owner.
function Slots:assign(n, roles)
  if n ~= 1 and n ~= 2 or roles[1] and roles[1] == roles[2] then
    return nil, "Each pad can control one player"
  end
  for slot = 1, n do
    local pad = roles[slot]
    if pad and not self.by_pad[pad] and self.owner[slot] ~= pad then
      return nil, "Controller disconnected. Choose a device again"
    end
  end
  self.players = n
  self.owner = {}
  self.notices = {}
  for slot = 1, n do
    self.owner[slot] = roles[slot] or nil
  end
  for _, rec in ipairs(self.recs) do
    local slot = (self.owner[1] == rec.pad and 1) or (self.owner[2] == rec.pad and 2)
    if slot then
      rec.slot, rec.state, rec.restored, rec.warned = slot, "quarantined", false, false
      bump(rec)
    else
      make_spare(self, rec)
    end
  end
  return true
end

function Slots:controllers()
  local pads = {}
  for index, rec in ipairs(self.recs) do
    pads[index] = rec.pad
  end
  return pads
end

-- The notices since the last call, oldest first.
function Slots:take_notices()
  local out = self.notices
  self.notices = {}
  return out
end

-- Per participating slot: "none" (never owned), "lost" (owner detached),
-- "wait" (attached, quarantined) or "ok" (active).
function Slots:status()
  local out = {}
  for s = 1, self.players do
    local o = self.owner[s]
    local rec = o and self.by_pad[o]
    if not o then
      out[s] = "none"
    elseif not rec then
      out[s] = "lost"
    elseif rec.state == "active" then
      out[s] = "ok"
    else
      out[s] = "wait"
    end
  end
  return out
end

-- Pads currently unassigned (attach order).
function Slots:spares()
  local n = 0
  for _, rec in ipairs(self.recs) do
    if rec.state == "unassigned" then
      n = n + 1
    end
  end
  return n
end

-- One tick: returns { [slot] = { buttons, leftx, lefty } } for the active
-- pads and advances the neutrality state machine. A pad that turns neutral in
-- this sample contributes from the next one.
function Slots:sample()
  local pads = {}
  for _, rec in ipairs(self.recs) do
    local pad = rec.pad
    if rec.state == "active" then
      if pad:isConnected() then
        local buttons = {}
        for _, b in ipairs(self.buttons) do
          if pad:isGamepadDown(b) then
            buttons[b] = true
          end
        end
        pads[rec.slot] = {
          buttons = buttons,
          leftx = pad:getGamepadAxis("leftx"),
          lefty = pad:getGamepadAxis("lefty"),
        }
      end
    elseif rec.state == "quarantined" then
      if neutral(self, pad) then
        rec.state = "active"
        bump(rec)
        notice(self, ("P%d PAD %s"):format(rec.slot, rec.restored and "BACK" or "READY"))
      elseif not rec.warned and pad:isConnected() then
        rec.warned = true
        notice(self, "PAD NEUTRAL FIRST")
      end
    elseif rec.state == "unassigned" and not rec.armed and neutral(self, pad) then
      rec.armed = true
    end
  end
  return pads
end

return M
