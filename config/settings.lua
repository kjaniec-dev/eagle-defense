-- Product defaults. Direct workloads continue to use config/bindings.lua.
local bindings = require("config.bindings")
local M = {
  actions = { "up", "down", "left", "right", "fire", "pause" },
  buttons = {
    "a",
    "b",
    "x",
    "y",
    "back",
    "guide",
    "start",
    "leftstick",
    "rightstick",
    "leftshoulder",
    "rightshoulder",
    "dpup",
    "dpdown",
    "dpleft",
    "dpright",
  },
  groups = {
    {
      name = "Display",
      rows = {
        { "fullscreen", "Window mode", { false, true }, { "Windowed", "Fullscreen" } },
        { "scale_mode", "Scaling", { "integer", "fit" } },
        { "vsync", "VSync", { true, false } },
        { "fps_limit", "Render cap", { 0, 30, 60, 90, 120, 144, 165, 180, 240 } },
      },
    },
    {
      name = "Effects",
      rows = {
        { "preset", "Lighting", { "balanced", "subtle", "cinematic" } },
        { "bloom", "Bloom", { true, false } },
        { "crt", "CRT", { false, true } },
        { "flash", "Flashes", { "full", "reduced", "off" } },
        { "shake", "Screen shake", { true, false } },
        { "reduced_motion", "Reduced motion", { false, true } },
        { "interpolation", "Smooth tanks", { false, true } },
      },
    },
    {
      name = "Audio",
      rows = {
        { "master", "Master volume" },
        { "music", "Music volume" },
        { "sfx", "Effects volume" },
      },
    },
  },
}

function M.binding_defaults()
  local function copy(map)
    local result = {}
    for _, action in ipairs(M.actions) do
      result[action] = { unpack(map[action]) }
    end
    return result
  end
  local keyboard = { copy(bindings.keyboard[1]), copy(bindings.keyboard[2]) }
  keyboard[1].pause = { "p" }
  keyboard[2].pause = { "backspace" }
  local pad = copy(bindings.gamepad)
  pad.pause = { "start" }
  return { keyboard = keyboard, gamepad = { pad, copy(pad) } }
end

return M
