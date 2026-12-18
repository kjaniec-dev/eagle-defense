local arena = require("src.app.states.arena")
local boot = require("src.app.states.boot")
local menu = require("src.app.states.menu")
local machine = require("src.core.statemachine")
local tuning = require("src.sim.tuning").load().values
local levels = require("tools.lib.levels")
local profile = require("src.app.profile")
local store = require("src.app.profile_store")
local sound = require("src.audio")
local backend = require("src.audio.backend_null")
local devices = require("src.input.devices")
local bindings = require("config.bindings")
local sha256 = require("tools.lib.sha256")
local stages = require("tests.sim.stage_helpers")
local mapper = require("src.input.mapper")
local terrain = require("src.sim.terrain")

local M = {
  tuning = tuning,
  model = profile.new(require("config.campaign"), tuning.score_max, sha256.hex),
}

function M.fs()
  local fs = { files = {}, writes = 0 }
  function fs.getInfo(path)
    local bytes = fs.files[path]
    if bytes then
      return { size = #bytes }
    end
  end
  function fs.read(path, limit)
    if fs.readable then
      return fs.readable(path, limit)
    end
    return fs.files[path]:sub(1, limit)
  end
  function fs.write(path, bytes)
    fs.writes = fs.writes + 1
    if fs.writable then
      return fs.writable(path, bytes)
    end
    fs.files[path] = bytes
    return true
  end
  return fs
end

function M.pad()
  return {
    buttons = {},
    axes = {},
    connected = true,
    isGamepad = function()
      return true
    end,
    isConnected = function(self)
      return self.connected
    end,
    isGamepadDown = function(self, button)
      return self.buttons[button] == true
    end,
    getGamepadAxis = function(self, axis)
      return self.axes[axis] or 0
    end,
  }
end

function M.window()
  local win = { mode = { fullscreen = false, vsync = 1 }, calls = 0 }
  function win.getMode()
    return 640, 360, win.mode
  end
  function win.setMode(_, _, flags)
    win.calls = win.calls + 1
    win.mode = flags
    if win.reject and win.calls == 1 then
      return false
    end
    return true
  end
  return win
end

function M.new(fs, pads, read_stage)
  fs = fs or M.fs()
  local x = { held = {}, pads = pads or {}, fs = fs, audio_events = {}, built = {} }
  _G.love = {
    keyboard = {
      isDown = function(k)
        return x.held[k] == true
      end,
    },
    joystick = {
      getJoysticks = function()
        return x.pads
      end,
    },
  }
  x.store = store.open(fs, M.model)
  x.devices = devices.new(bindings)
  x.devices.strict_neutral = true
  local ctx = {
    read_stage = read_stage or levels.read_stage,
    debug_hud = false,
    quit = function()
      x.quit = true
    end,
    audio = sound.new({
      backend_factory = function()
        return backend.new(function(event, handle)
          x.audio_events[#x.audio_events + 1] = { event, handle }
        end)
      end,
    }),
    display = function(applied)
      x.applied = applied
    end,
    alpha = function()
      return 0.5
    end,
    warm = {
      derived = function()
        x.built[#x.built + 1] = "derived"
      end,
      terrain = function()
        x.built[#x.built + 1] = "terrain"
      end,
    },
  }
  x.menu = menu.new(ctx, x.store, M.window(), {}, x.devices, _G.love.keyboard.isDown)
  ctx.product = x.menu
  assert(x.menu:apply(x.store.value.settings))
  x.arena = arena.new(ctx)
  x.machine = machine.new({
    states = { menu = x.menu, arena = x.arena, boot = boot.new(ctx) },
    transitions = {
      boot = { menu = true },
      menu = { arena = true },
      arena = { menu = true, arena = true },
    },
  })
  ctx.machine = x.machine
  x.machine:start("boot")

  function x:tick(frame)
    self.machine:flush()
    local input = self.menu:tick(1 / 60)
    if input then
      self.machine:dispatch("tick", frame or input)
    end
  end
  function x:tap(key)
    local product = self.menu
    if #product.stack > 0 or self.arena.transition then
      product.input:key(key, true)
      product.input:key(key, false)
    else
      self.devices:keypressed(key, key, false)
      self.devices:keyreleased(key)
    end
    self:tick()
  end
  function x:pad_tap(pad, button)
    local product = self.menu
    self:tick() -- the controller must sample neutral after opening a screen
    product.input:button(pad, button, true)
    product.input:button(pad, button, false)
    self:tick()
  end
  function x:button(label, pad)
    local page = assert(self.menu:model())
    for _ = 1, #page.rows do
      if page.rows[page.focus].label == label then
        assert(not page.rows[page.focus].disabled)
        if pad then
          self:pad_tap(pad, "a")
        else
          self:tap("return")
        end
        return
      end
      if pad then
        self:pad_tap(pad, "dpdown")
      else
        self:tap("down")
      end
      page = assert(self.menu:model())
    end
    error("Unknown active row " .. label)
  end
  function x:settle()
    for _ = 1, 45 do
      self:tick()
      if not self.arena.transition then
        return
      end
      self.arena:prepare_product_frame()
    end
    error("Stage card did not resolve")
  end
  function x:start(players, continue)
    self:tick()
    self:button("Play")
    self:button(players == 1 and "Solo" or "Local Co-op")
    self:button(continue and "Continue" or "New Game")
    self:settle()
  end
  return x
end

-- Seed the last engagement of a real loaded map. The next sim tick still
-- resolves the projectile, awards the registered score and clears the stage.
function M.last_enemy(board, slot)
  local function empty(col, line)
    for r = line, line + 3 do
      for c = col - 1, col + 3 do
        if board.cells[r * 52 + c + 1] ~= terrain.EMPTY then
          return false
        end
      end
    end
    return true
  end
  for r = 0, 40 do
    for c = 1, 45 do
      if empty(c, r) then
        stages.skip_roster(board, #board.spawner.roster - board.spawner.next)
        local e = stages.enemy(board, board.spawner.roster[board.spawner.next], c * 64, r * 64)
        e.hp = 1
        stages.player_bullet(board, slot, e.x + 5, e.y + 100, "right", 17)
        return
      end
    end
  end
  error("No clear test engagement")
end

function M.defeat(x)
  local world = x.arena.world
  stages.player_bullet(world, 1, world.hq.x + 40, world.hq.y + 40, "down", 17)
  x:tick(mapper.empty_frame())
  assert(x.arena.phase == "over")
end

return M
