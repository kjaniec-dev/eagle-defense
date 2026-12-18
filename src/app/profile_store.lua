local profile = require("src.app.profile")
local settings = require("src.app.settings")
local M = { FILES = { "profile-a.lua", "profile-b.lua" } }
local Store = {}
Store.__index = Store

local function read(fs, path)
  local checked, info = pcall(fs.getInfo, path)
  if not checked then
    return nil, "unrecoverable"
  elseif not info then
    return nil, "missing"
  end
  if info.type == "directory" or not info.size or info.size > profile.LIMIT then
    return nil, "unrecoverable"
  end
  local ok, bytes = pcall(fs.read, path, profile.LIMIT + 1)
  if not ok or type(bytes) ~= "string" or #bytes ~= info.size or #bytes > profile.LIMIT then
    return nil, "unrecoverable"
  end
  return bytes
end

local function write(fs, path, bytes)
  local ok, written = pcall(fs.write, path, bytes)
  return ok and written
end

local function backup(fs, path, bytes)
  local destination = path .. ".corrupt"
  local old, status = read(fs, destination)
  if old == bytes then
    return true
  end
  return status == "missing" and write(fs, destination, bytes) and read(fs, destination) == bytes
end

function M.open(fs, model)
  local self = setmetatable({
    fs = fs,
    model = model,
    sequence = 0,
    value = model.defaults(),
    pending = {},
    corrupt = {},
  }, Store)
  local selected, selected_bytes, other, other_slot
  for slot, path in ipairs(M.FILES) do
    local bytes, problem = read(fs, path)
    if bytes then
      local envelope, status = model.decode(bytes)
      if status == "future" then
        self.readonly = "Profile from a newer version. Saving unavailable"
      elseif status == "other campaign" then
        if not other or envelope.sequence > other.sequence then
          other, other_slot = envelope, slot
        end
      elseif envelope then
        if not selected or envelope.sequence > selected.sequence then
          selected, selected_bytes, self.slot = envelope, bytes, slot
        elseif envelope.sequence == selected.sequence and bytes ~= selected_bytes then
          self.notice = "Profile slots disagree. Using slot A"
        end
      else
        self.corrupt[slot] = bytes
      end
    elseif problem ~= "missing" then
      self.readonly = "Profile slot cannot be read safely"
    end
  end
  if other then
    self.readonly = self.readonly or "Other campaign profile. Saving unavailable"
    if not selected or other.sequence > selected.sequence then
      selected, self.slot = other, other_slot
    end
  end
  if selected then
    self.sequence, self.value = selected.sequence, selected.payload
  elseif next(self.corrupt) then
    self.notice = "Profile damaged. Default settings loaded"
  end
  if not self.readonly then
    for slot, bytes in pairs(self.corrupt) do
      if not backup(fs, M.FILES[slot], bytes) then
        self.readonly = "Profile backup failed. Saving unavailable"
        break
      end
    end
  end
  return self
end

-- Append a validated snapshot against the latest logical state. A later
-- mutation never replaces a pending write or changes its assigned order.
function Store:mutate(change)
  local sequence = self.sequence + #self.pending + 1
  if sequence > profile.SEQUENCE_MAX then
    self.readonly = "Profile sequence exhausted. Saving unavailable"
    sequence = profile.SEQUENCE_MAX
  end
  local value = settings.copy(self.value)
  local changed, result = change(value, sequence)
  if changed then
    if not self.readonly then
      self.pending[#self.pending + 1] = {
        bytes = self.model.encode(value, sequence),
        sequence = sequence,
      }
    end
    self.value = value
  end
  return result
end

function Store:flush()
  if self.readonly or not self.pending[1] then
    return not self.readonly
  end
  local next_slot = self.slot == 1 and 2 or 1
  local item, path = self.pending[1], M.FILES[next_slot]
  if not write(self.fs, path, item.bytes) or read(self.fs, path) ~= item.bytes then
    self.error = "Profile save pending. Retry from Settings"
    return false
  end
  local checked, status = self.model.decode(item.bytes)
  if status ~= "ok" or checked.sequence ~= item.sequence then
    self.error = "Profile verification failed. Retry from Settings"
    return false
  end
  self.slot, self.sequence = next_slot, item.sequence
  table.remove(self.pending, 1)
  self.error = #self.pending > 0 and "Profile save pending. Retry from Settings" or nil
  return true
end

function Store:status()
  return self.readonly or self.error or self.notice
end

return M
