local config = require("config.settings")
local serialize = require("src.core.serialize")
local M = {}

local options = {}
for _, group in ipairs(config.groups) do
  for _, row in ipairs(group.rows) do
    options[row[1]] = row[3] or { 100 }
  end
end

function M.copy(value)
  return assert(serialize.decode(serialize.encode(value)))
end

function M.defaults()
  local result = { bindings = config.binding_defaults() }
  for key, values in pairs(options) do
    result[key] = values[1]
  end
  return result
end

function M.integer(value, lo, hi)
  return type(value) == "number" and value >= lo and value <= hi and value == math.floor(value)
end

function M.array(value, min, max)
  if type(value) ~= "table" then
    return false
  end
  local count = 0
  for key in pairs(value) do
    if not M.integer(key, 1, max) then
      return false
    end
    count = count + 1
  end
  for i = 1, count do
    if value[i] == nil then
      return false
    end
  end
  return count >= min
end

local function contains(list, value)
  for _, candidate in ipairs(list) do
    if candidate == value then
      return true
    end
  end
  return false
end

-- Escape always cancels capture, and F8 remains the snapshot shortcut.
function M.valid_key(key)
  return type(key) == "string"
      and #key <= 24
      and key ~= "escape"
      and key ~= "f8"
      and (key:match("^[a-z0-9]$") or key:match("^f[1-9]$") or key:match("^f1%d$") or key:match(
        "^f2[0-4]$"
      ) or key:match("^kp[0-9%*/%+%-%.=,]$") or contains({
        "up",
        "down",
        "left",
        "right",
        "space",
        "backspace",
        "return",
        "tab",
        "insert",
        "delete",
        "home",
        "end",
        "pageup",
        "pagedown",
        "kpenter",
        "lctrl",
        "rctrl",
        "lshift",
        "rshift",
        "lalt",
        "ralt",
        "lgui",
        "rgui",
        "-",
        "=",
        "[",
        "]",
        "\\",
        ";",
        "'",
        ",",
        ".",
        "/",
        "`",
      }, key))
      and true
    or false
end

function M.validate_bindings(input)
  if type(input) ~= "table" then
    return nil, "Invalid controls"
  end
  for key in pairs(input) do
    if key ~= "keyboard" and key ~= "gamepad" then
      return nil, "Invalid device class"
    end
  end
  for _, class in ipairs({ "keyboard", "gamepad" }) do
    if not M.array(input[class], 2, 2) then
      return nil, "Both player bindings are required"
    end
    local used = {}
    for p, map in ipairs(input[class]) do
      if class == "gamepad" then
        used = {}
      end
      if type(map) ~= "table" then
        return nil, "Invalid controls"
      end
      for key in pairs(map) do
        if not contains(config.actions, key) then
          return nil, "Invalid action"
        end
      end
      for _, action in ipairs(config.actions) do
        local list = map[action]
        local minimum = class == "gamepad" and action ~= "fire" and action ~= "pause" and 0 or 1
        if not M.array(list, minimum, 2) then
          return nil, ("P%d %s needs a usable binding"):format(p, action)
        end
        for _, name in ipairs(list) do
          local valid = class == "keyboard" and M.valid_key(name)
            or class == "gamepad" and contains(config.buttons, name)
          if not valid then
            return nil, "That input is reserved or unsupported"
          end
          if used[name] then
            return nil, ("%s already controls %s"):format(name, used[name])
          end
          used[name] = ("P%d %s"):format(p, action)
        end
      end
    end
  end
  return true
end

function M.validate(value)
  if type(value) ~= "table" then
    return nil, "Invalid settings"
  end
  for key in pairs(value) do
    if key ~= "bindings" and not options[key] then
      return nil, "Unknown setting"
    end
  end
  for key, values in pairs(options) do
    local v = value[key]
    local ok
    if key == "master" or key == "music" or key == "sfx" then
      ok = M.integer(v, 0, 100) and v % 5 == 0
    elseif key == "fps_limit" then
      ok = v == 0 or M.integer(v, 30, 240)
    else
      ok = contains(values, v)
    end
    if not ok then
      return nil, "Invalid " .. key
    end
  end
  return M.validate_bindings(value.bindings)
end

function M.effective(value, cli)
  local result = M.copy(value)
  for _, key in ipairs({ "scale_mode", "vsync", "preset", "bloom", "crt", "flash", "lights" }) do
    if cli[key] ~= nil then
      result[key] = cli[key]
    end
  end
  if cli.fps_explicit then
    result.fps_limit = cli.fps_limit or 0
  end
  result.interpolation = result.interpolation and not result.reduced_motion
  result.shake = result.shake and not result.reduced_motion
  return result
end

-- The display operation is the only fallible apply step, and precedes input,
-- audio and presentation changes.
function M.apply(value, cli, window, previous)
  local ok, err = M.validate(value)
  if not ok then
    return nil, err
  end
  local result = M.effective(value, cli)
  if previous and previous.fullscreen == result.fullscreen and previous.vsync == result.vsync then
    return result
  end
  local w, h, flags = window.getMode()
  local next_flags = {}
  for key, v in pairs(flags) do
    next_flags[key] = v
  end
  next_flags.fullscreen = result.fullscreen
  next_flags.fullscreentype = "desktop"
  next_flags.vsync = result.vsync and 1 or 0
  if
    not previous
    and not cli.window_w
    and flags.fullscreen == next_flags.fullscreen
    and flags.vsync == next_flags.vsync
  then
    return result
  end
  local called, applied = pcall(
    window.setMode,
    not previous and cli.window_w or w,
    not previous and cli.window_h or h,
    next_flags
  )
  if not called or not applied then
    local restored, success = pcall(window.setMode, w, h, flags)
    return nil,
      restored and success and "Display mode could not be applied"
        or "Display mode failed. Window restore unavailable"
  end
  return result
end

return M
