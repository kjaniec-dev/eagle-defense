-- Product screen stack and campaign routing. The arena owns the live world,
-- including the entry carry, stage preparation and terminal result.
local campaign = require("src.sim.campaign")
local config = require("config.settings")
local controls = require("src.input.menu")
local mapper = require("src.input.mapper")
local settings = require("src.app.settings")
local bindings = require("config.bindings")
local serialize = require("src.core.serialize")
local M = {}
local Menu = {}
Menu.__index = Menu

local modes = { "Solo", "Local Co-op" }
local function row(label, action, detail, value, disabled)
  return { label = label, action = action, detail = detail, value = value, disabled = disabled }
end

local function chapter(stage)
  local _, name = campaign.chapter_of(stage)
  return name
end

local function as_bindings(value)
  return { keyboard = value.keyboard, gamepad = value.gamepad, stick = bindings.stick }
end

function M.new(ctx, store, window, cli, devices, key_down)
  return setmetatable({
    ctx = ctx,
    store = store,
    window = window,
    cli = cli,
    devices = devices,
    input = controls.new(key_down),
    stack = {},
    players = 1,
  }, Menu)
end

function Menu:rebase()
  self.devices:rebase()
  self.input:reset(self.devices.slots:controllers())
  self.mapper = mapper.new(self.devices.bindings)
end

function Menu:apply(value)
  local effective, message = settings.apply(value, self.cli, self.window, self.settings)
  if not effective then
    self:rebase()
    return nil, message
  end
  self.settings = effective
  self.devices:configure(as_bindings(value.bindings))
  self.ctx.audio.volume(value.master, value.music, value.sfx)
  self.ctx.display(effective)
  local arena = self:arena()
  if arena then
    arena:apply_product_settings(effective)
  end
  self:rebase()
  return true
end

function Menu:arena()
  local machine = self.ctx.machine
  return machine and machine.current_name == "arena" and machine.current or nil
end

function Menu:alpha()
  return #self.stack == 0 and self.ctx.alpha() or nil
end

function Menu:push(id, data)
  self.error = nil
  local page = data or {}
  page.id, page.focus = id, page.focus or 1
  self.stack[#self.stack + 1] = page
  self:rebase()
end

function Menu:pop()
  self.error = nil
  table.remove(self.stack)
  self:rebase()
end

function Menu:enter(route)
  self.stack = {}
  self:push("title")
  if route and route.setup then
    self:push("mode", { focus = self.players })
    self:setup(self.players)
  end
  self.error = route and route.error
end

function Menu:confirm(title, detail, action)
  self:push("confirm", { title = title, detail = detail, confirm = action })
end

function Menu:settings_page()
  self.draft = settings.copy(self.store.value.settings)
  self:push("settings")
end

function Menu:dirty()
  return serialize.encode(self.draft) ~= serialize.encode(self.store.value.settings)
end

function Menu:discard_settings()
  self.draft = nil
  self:pop()
end

function Menu:apply_draft()
  local ok, err = self:apply(self.draft)
  if not ok then
    self.error = err
    return
  end
  self.store:mutate(function(value)
    if not self:dirty() then
      return false
    end
    value.settings = settings.copy(self.draft)
    return true
  end)
  self.store:flush()
  self:discard_settings()
end

function Menu:setup(players)
  self.players = players
  local owner = self.devices.slots.owner
  self:push("setup", {
    roles = { owner[1] or false, players == 2 and owner[2] or false },
    focus = players + 1,
  })
end

function Menu:device_text(pad, slot)
  if not pad then
    return "Keyboard"
  end
  for index, device in ipairs(self.devices.slots:controllers()) do
    if device == pad then
      local rec = self.input.pads[device]
      local status = rec and rec.blocked and " neutral first" or ""
      return ("Pad %d%s"):format(index, status)
    end
  end
  return ("P%d reserved"):format(slot)
end

function Menu:adjust_role(page, slot, delta)
  local devices = { false }
  for _, pad in ipairs(self.devices.slots:controllers()) do
    devices[#devices + 1] = pad
  end
  local current = page.roles[slot]
  local index = 1
  for i, pad in ipairs(devices) do
    if pad == current then
      index = i
      break
    end
  end
  local pad = devices[(index - 1 + delta) % #devices + 1]
  local other = 3 - slot
  if pad and pad == page.roles[other] then
    page.roles[other] = current and self.devices.slots.by_pad[current] and current or false
  end
  page.roles[slot] = pad
end

function Menu:commit_roles(roles)
  local ok, err = self.devices:assign(self.players, roles)
  if not ok then
    self.error = err
    return false
  end
  self:rebase()
  return true
end

function Menu:start(ranked, roles)
  if roles and not self:commit_roles(roles) then
    return
  end
  local stage = ranked and 1 or self.store.value.progress[self.players].highest_stage
  self.store:flush()
  self.stack = {}
  self.ctx.machine:request("arena", { stage = stage, players = self.players, ranked = ranked })
  self:rebase()
end

function Menu:installed(arena)
  self.store:mutate(function(value)
    return self.store.model.install(value, arena.players, arena.stage)
  end)
  self.store:flush()
end

function Menu:terminal_result(arena)
  if arena.terminal or (arena.phase ~= "over" and arena.phase ~= "complete") then
    return
  end
  arena.terminal = true
  local scores = arena:scores(arena.result)
  local completed = arena.phase == "complete"
  local total = scores[1] + (scores[2] or 0)
  local rank = self.store:mutate(function(value, sequence)
    return self.store.model.finish(
      value,
      sequence,
      arena.players,
      arena.stage,
      completed,
      arena.ranked and total or nil
    )
  end)
  self.store:flush()
  self.stack = {}
  self:push("result", {
    stage = arena.stage,
    scores = scores,
    players = arena.players,
    completed = completed,
    ranked = arena.ranked,
    rank = rank,
    reason = arena.result.reason,
    total = total,
  })
end

function Menu:pause(arena)
  if #self.stack > 0 or arena.phase ~= "play" or arena.transition then
    return
  end
  self.ctx.audio.suspend(true)
  require("src.render.presentation").motion(arena.pres, arena.world, arena.interpolate)
  self:push("pause")
end

function Menu:resume()
  self.ctx.audio.suspend(false)
  self:pop()
end

function Menu:transition_canceled(kind, message)
  if kind == "entry" then
    self.ctx.machine:request("menu", { setup = true, error = message })
  elseif kind == "retry" then
    self:push("pause")
  else
    self:rebase()
  end
  self.error = message
end

function Menu:leave()
  self.store:flush()
  self.ctx.machine:request("menu")
end

function Menu:focus(flag)
  self.input.focused = flag
  self.focus_pause = not flag or self.focus_pause
  self:rebase()
end

function Menu:close_request()
  local page = self.stack[#self.stack]
  if not page or page.id ~= "confirm" or not page.quit then
    local arena = self:arena()
    if arena then
      self:pause(arena)
    end
    self:confirm("Quit Eagle Defense?", "Your saved campaign progress will be kept.", self.ctx.quit)
    self.stack[#self.stack].quit = true
  end
end

function Menu:tick(dt)
  local arena = self:arena()
  if self.focus_pause and not (arena and arena.transition and arena.transition.installed) then
    if arena then
      self:pause(arena)
    end
    self.focus_pause = false
  end
  local stack, input = self.stack, self.input
  if #stack > 0 or arena and arena.transition then
    local page = stack[#stack]
    local event = input:sample(
      dt,
      self.devices.slots:controllers(),
      self.devices.slots.owner,
      page and page.id == "capture"
    )
    if page then
      if event then
        self:action(page, event)
      end
      if input.focused and page.id == "result" and self.stack[#self.stack] == page then
        arena:animate_result()
      end
      return
    end
    if event and event.action == "back" and arena.transition and not arena.transition.installed then
      arena:cancel_transition()
    elseif input.focused then
      arena:advance_transition(dt)
    end
    return
  end
  if arena and input.focused then
    return self.mapper:update(self.devices:sample())
  end
end

function Menu:capture(page, event)
  -- A named key can always escape capture. Pad buttons remain bindable even
  -- when they also have a fixed menu action.
  if event.source == "keyboard" and event.name == "escape" then
    self:pop()
    return
  end
  if event.source ~= page.class or event.name == "stick" then
    return
  end
  local owner = self.devices.slots.owner[page.player]
  if
    event.pad
    and (
      event.owner and event.owner ~= page.player
      or owner and self.devices.slots.by_pad[owner] and owner ~= event.pad
    )
  then
    self.error = "Use the controller assigned to this player"
    return
  end
  local candidate = settings.copy(self.draft.bindings)
  local list = candidate[page.class][page.player][page.action]
  list[page.alternative] = event.name
  local ok, err = settings.validate_bindings(candidate)
  if not ok then
    self.error = err
    return
  end
  self.draft.bindings = candidate
  self:pop()
end

function Menu:reset_controls(page)
  local candidate = settings.copy(self.draft.bindings)
  candidate[page.class][page.player] = config.binding_defaults()[page.class][page.player]
  local ok, err = settings.validate_bindings(candidate)
  if ok then
    self.draft.bindings = candidate
  else
    self.error = err
  end
end

local function value_label(value, names, index, key)
  if names then
    return names[index]
  elseif type(value) == "boolean" then
    return value and "On" or "Off"
  elseif key == "fps_limit" then
    return value == 0 and "Off" or value .. " FPS"
  elseif type(value) == "number" then
    return value .. "%"
  end
  return value
end

local details = {
  fullscreen = "Use the desktop display mode.",
  scale_mode = "Integer preserves pixel size. Fit fills more of the window.",
  fps_limit = "Limits rendering. Gameplay stays at 60 ticks per second.",
  preset = "Choose the intensity of battlefield lighting.",
  flash = "Adjust flashes while retaining steady combat cues.",
  reduced_motion = "Disables shaking, fades and smooth tank motion.",
  interpolation = "Smooths visible tank motion between gameplay ticks.",
}

function Menu:option(data)
  local key, label, values, names = unpack(data)
  local value, index = self.draft[key], 1
  if values then
    for i, v in ipairs(values) do
      if v == value then
        index = i
      end
    end
  end
  local locked = self.cli[key] ~= nil and key ~= "music"
    or key == "fps_limit" and self.cli.fps_explicit
  local reduced = self.draft.reduced_motion and (key == "shake" or key == "interpolation")
  local r = row(
    label,
    nil,
    locked and "Set for this launch by a command-line option" or details[key],
    reduced and "Disabled by reduced motion" or value_label(value, names, index, key),
    locked or reduced
  )
  r.adjust = function(delta)
    if values then
      self.draft[key] = values[(index - 1 + delta) % #values + 1]
    else
      self.draft[key] = math.max(0, math.min(100, value + delta * 5))
    end
  end
  return r
end

function Menu:roles(page)
  local rows = {}
  for slot = 1, self.players do
    local r = row(
      ("P%d device"):format(slot),
      nil,
      "Keyboard stays available for this player.",
      self:device_text(page.roles[slot], slot)
    )
    r.adjust = function(delta)
      self:adjust_role(page, slot, delta)
    end
    rows[#rows + 1] = r
  end
  return rows
end

local function back_row(self)
  return row("Back", function()
    self:back()
  end)
end

local pages = {}

function pages.title(self)
  return "Eagle Defense",
    {
      row("Play", function()
        self:push("mode")
      end, "Deploy in Solo or Local Co-op."),
      row("High Scores", function()
        self:push("scores", { players = 1 })
      end, "View the local leaderboards."),
      row("Settings", function()
        self:settings_page()
      end, "Display, audio and player controls."),
      row("Quit", function()
        self:close_request()
      end),
    }
end

function pages.mode(self)
  return "Select mode",
    {
      row("Solo", function()
        self:setup(1)
      end, "One tank crew. One player.", "1 PLAYER"),
      row("Local Co-op", function()
        self:setup(2)
      end, "Two crews on the same screen.", "2 PLAYERS"),
      back_row(self),
    }
end

local function continue_row(self, roles)
  local stage = self.store.value.progress[self.players].highest_stage
  return row(
    "Continue",
    function()
      self:start(false, roles)
    end,
    stage > 1 and "Fresh session with default lives, base upgrades and zero score. Unranked."
      or "Unlock Stage 02 in this mode to continue.",
    stage > 1 and ("Stage %02d / %s"):format(stage, chapter(stage)) or "Locked",
    stage <= 1
  )
end

function pages.setup(self, page)
  local rows = self:roles(page)
  rows[#rows + 1] = row("New Game", function()
    self:start(true, page.roles)
  end, "Start at Stage 01. Eligible for local high scores.")
  rows[#rows + 1] = continue_row(self, page.roles)
  rows[#rows + 1] = back_row(self)
  return modes[self.players], rows
end

function pages.pause(self)
  local arena = self:arena()
  return "Paused",
    {
      row("Resume", function()
        self:resume()
      end, "Return to the current battle."),
      row("Retry Stage", function()
        self:confirm(
          "Retry this stage?",
          "Restart with the stage entry lives and upgrades. This run becomes unranked.",
          function()
            self.stack = {}
            self:rebase()
            arena:product_retry()
          end
        )
      end, "Restart the stage from its entry state. Unranked."),
      row("Devices", function()
        local owner = self.devices.slots.owner
        self:push("devices", { roles = { owner[1] or false, owner[2] or false } })
      end),
      row("Settings", function()
        self:settings_page()
      end),
      row("Title", function()
        self:confirm("Return to title?", "Leave this run. Reached stages stay unlocked.", function()
          self:leave()
        end)
      end),
    }
end

function pages.devices(self, page)
  local rows = self:roles(page)
  rows[#rows + 1] = row("Apply devices", function()
    if self:commit_roles(page.roles) then
      self:pop()
    end
  end)
  rows[#rows + 1] = back_row(self)
  return "Player devices", rows
end

function pages.scores(self, page)
  local r = row(
    "Leaderboard",
    nil,
    "Ranked runs begin at Stage 01 and finish without a Retry.",
    modes[page.players]
  )
  r.adjust = function()
    page.players = 3 - page.players
  end
  return "High Scores", { r, back_row(self) }
end

function pages.result(self)
  return self:arena().phase == "complete" and "Campaign complete" or "Game over",
    {
      row("New Run", function()
        self:start(true)
      end, "Start a ranked run at Stage 01."),
      continue_row(self),
      row("Title", function()
        self:leave()
      end),
    }
end

function pages.confirm(self, page)
  return page.title,
    {
      row("Cancel", function()
        self:pop()
      end, page.detail),
      row("Confirm", page.confirm, page.detail),
    }
end

function pages.discard(self)
  return "Discard changes?",
    {
      row("Keep editing", function()
        self:pop()
      end),
      row("Discard", function()
        self:pop()
        self:discard_settings()
      end),
    }
end

function pages.settings(self)
  local rows = {}
  for index, group in ipairs(config.groups) do
    rows[#rows + 1] = row(group.name, function()
      self:push("options", { group = index })
    end)
  end
  rows[#rows + 1] = row("Controls", function()
    self:push("controls")
  end)
  rows[#rows + 1] = row("Apply", function()
    self:apply_draft()
  end, "Save and use these settings.")
  if #self.store.pending > 0 then
    rows[#rows + 1] = row("Retry save", function()
      self.store:flush()
    end)
  end
  rows[#rows + 1] = back_row(self)
  return "Settings", rows
end

function pages.options(self, page)
  local group = config.groups[page.group]
  local rows = {}
  for _, option in ipairs(group.rows) do
    rows[#rows + 1] = self:option(option)
  end
  rows[#rows + 1] = back_row(self)
  return group.name, rows
end

function pages.controls(self)
  local rows = {}
  for p = 1, 2 do
    for _, class in ipairs({ "keyboard", "gamepad" }) do
      rows[#rows + 1] = row(("P%d %s"):format(p, class), function()
        self:push("bindings", { player = p, class = class })
      end)
    end
  end
  rows[#rows + 1] = back_row(self)
  return "Controls", rows
end

function pages.bindings(self, page)
  local rows = {}
  for _, action in ipairs(config.actions) do
    local list = self.draft.bindings[page.class][page.player][action]
    rows[#rows + 1] = row(
      action,
      function()
        self:push("alternatives", { player = page.player, class = page.class, action = action })
      end,
      "Choose either of two button or key bindings.",
      #list > 0 and table.concat(list, " / ") or "Stick only"
    )
  end
  rows[#rows + 1] = row("Reset defaults", function()
    self:reset_controls(page)
  end)
  rows[#rows + 1] = back_row(self)
  return ("P%d %s"):format(page.player, page.class), rows
end

function pages.alternatives(self, page)
  local rows = {}
  local list = self.draft.bindings[page.class][page.player][page.action]
  for i = 1, 2 do
    rows[#rows + 1] = row(("Binding %d"):format(i), function()
      self:push(
        "capture",
        { player = page.player, class = page.class, action = page.action, alternative = i }
      )
    end, nil, list[i] or "Unbound", i == 2 and not list[1])
  end
  rows[#rows + 1] = row("Clear second binding", function()
    self.draft.bindings[page.class][page.player][page.action][2] = nil
  end, nil, nil, not list[2])
  rows[#rows + 1] = back_row(self)
  return page.action, rows
end

function pages.capture(_, page)
  return page.class == "keyboard" and "Press a key" or "Press a gamepad button",
    {
      row(
        "Escape cancels",
        nil,
        ("P%d / %s / Binding %d"):format(page.player, page.action, page.alternative),
        nil,
        true
      ),
    }
end

function Menu:back()
  local page = self.stack[#self.stack]
  if page.id == "title" then
    self:close_request()
  elseif page.id == "pause" then
    self:resume()
  elseif page.id == "result" then
    self:leave()
  elseif page.id == "settings" and self:dirty() then
    self:push("discard")
  elseif page.id == "settings" then
    self:discard_settings()
  else
    self:pop()
  end
end

local function find_focus(rows, start, step)
  for i = 1, #rows do
    local index = (start - 1 + step * i) % #rows + 1
    if not rows[index].disabled then
      return index
    end
  end
  return start
end

function Menu:action(page, event)
  if page.id == "capture" then
    self:capture(page, event)
    return
  end
  local _, rows = pages[page.id](self, page)
  if rows[page.focus].disabled then
    page.focus = find_focus(rows, page.focus, 1)
  end
  local r, action = rows[page.focus], event.action
  if action == "back" then
    self.ctx.audio.feedback(false)
    self:back()
  elseif action == "section" and page.id == "options" then
    page.group, page.focus = page.group % #config.groups + 1, 1
    self:rebase()
  elseif
    action == "up"
    or action == "down"
    or page.id == "mode" and (action == "left" or action == "right")
  then
    local previous = action == "up" or action == "left"
    page.focus = find_focus(rows, page.focus, previous and -1 or 1)
    self.ctx.audio.feedback(false)
  elseif not r.disabled then
    if r.adjust and (action == "left" or action == "right" or action == "confirm") then
      r.adjust(action == "left" and -1 or 1)
      self.ctx.audio.feedback(false)
    elseif r.action and action == "confirm" then
      self.ctx.audio.feedback(true)
      r.action()
    end
  end
end

function Menu:model()
  local page = self.stack[#self.stack]
  if not page then
    return
  end
  local title, rows = pages[page.id](self, page)
  if rows[page.focus].disabled then
    page.focus = find_focus(rows, page.focus, 1)
  end
  local unsupported = next(self.devices.slots.unsupported)
  local arena = self:arena()
  local install = arena and arena.transition
  local status = self.error or self.store:status()
  if not status and page.id == "options" and page.group == 3 then
    status = self.ctx.audio.status()
  end
  if not status and unsupported and (page.id == "setup" or page.id == "devices") then
    status = "Unsupported controller connected"
  end
  return {
    id = page.id,
    title = title,
    rows = rows,
    focus = page.focus,
    source = self.input.source,
    board = page.id == "scores" and self.store.value.scores[page.players] or nil,
    result = page.id == "result" and page or nil,
    pause = page.id == "pause" and arena and arena.phase == "play" and {
      stage = arena.stage,
      name = chapter(arena.stage),
      ranked = arena.ranked,
    } or nil,
    modal = arena ~= nil and not install,
    status = status,
  }
end

function Menu:draw()
  local view = self:model()
  if view then
    require("src.ui.menu").draw(love.graphics, view)
  elseif not (self:arena() and self:arena().transition) then
    local status = self.store.error or self.store.readonly
    if status then
      require("src.ui.menu").status(love.graphics, status)
    end
  end
end

return M
