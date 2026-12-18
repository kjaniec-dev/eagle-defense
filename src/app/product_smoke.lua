-- Bounded real-app product smoke. Menu input travels through LÖVE's event
-- queue and the ordinary app callbacks. Profile files use the smoke identity.
local mapper = require("src.input.mapper")
local storage = require("src.app.profile_store")
local sim = require("src.sim.sim")
local M = {}

local function tap(key)
  love.event.push("keypressed", key, key, false)
  love.event.push("keyreleased", key, key)
end

local function select_row(view, label)
  assert(view, "expected a product menu")
  for _, r in ipairs(view.rows) do
    if r.label == label and not r.disabled then
      tap(view.rows[view.focus].label == label and "return" or "down")
      return
    end
  end
  error("product smoke: missing row " .. label)
end

function M.new()
  return { phase = "title", seen = {} }
end

function M.frame(state, app, capture, stats)
  assert(app.loop.tick < 250, "product smoke did not reach " .. state.phase)
  local menu = app.product
  local view = menu:model()
  local arena = menu:arena()
  local phase = state.phase
  local page = view and view.id
  local function snap(id)
    if not state.seen[id] then
      capture(id)
      state.seen[id] = true
    end
  end

  if phase == "title" then
    assert(page == "title")
    snap("title")
    select_row(view, "Play")
    state.phase = "mode"
  elseif phase == "mode" then
    assert(page == "mode")
    snap("mode")
    if view.focus == 2 then
      state.phase = "setup"
    end
    select_row(view, "Local Co-op")
  elseif phase == "setup" then
    assert(page == "setup" and view.title == "Local Co-op")
    snap("setup")
    select_row(view, "New Game")
    state.phase = "entry"
  elseif phase == "entry" then
    if not arena then
      return
    end
    if arena.transition then
      if arena.transition.time >= 0.12 then
        snap("stage-card")
      end
      return
    end
    assert(arena and arena.world.players == 2 and arena.world.stage == 1 and arena.ranked)
    assert(arena.world.tick == 0)
    state.phase = "live"
  elseif phase == "live" then
    assert(arena and arena.phase == "play")
    if arena.world.tick == 1 then
      tap("space")
      return
    end
    if arena.world.tick < 6 then
      return
    end
    assert(arena.counts.shots == 1)
    state.drawcalls, state.switches = stats.drawcalls, stats.canvasswitches
    state.before = sim.hash(arena.world)
    state.seed = arena.recording.header.seed
    tap("backspace")
    state.phase = "pause"
  elseif phase == "pause" then
    assert(page == "pause" and sim.hash(arena.world) == state.before)
    snap("pause")
    if view.rows[view.focus].label == "Settings" then
      state.phase = "settings"
    end
    select_row(view, "Settings")
  elseif phase == "settings" then
    assert(page == "settings")
    snap("settings")
    if view.rows[view.focus].label == "Effects" then
      state.phase = "effects"
    end
    select_row(view, "Effects")
  elseif phase == "effects" then
    assert(page == "options" and view.title == "Effects")
    if view.rows[view.focus].label == "Flashes" then
      tap("right")
      state.phase = "effects_back"
    else
      tap("down")
    end
  elseif phase == "effects_back" then
    assert(view.rows[view.focus].value == "reduced")
    snap("effects")
    tap("escape")
    state.phase = "apply"
  elseif phase == "apply" then
    assert(page == "settings")
    if view.rows[view.focus].label == "Apply" then
      state.phase = "retry"
    end
    select_row(view, "Apply")
  elseif phase == "retry" then
    assert(page == "pause" and sim.hash(arena.world) == state.before)
    assert(arena.flash == "reduced")
    local saved = storage.open(love.filesystem, menu.store.model)
    assert(saved.value.settings.flash == "reduced")
    if view.rows[view.focus].label == "Retry Stage" then
      state.phase = "confirm"
    end
    select_row(view, "Retry Stage")
  elseif phase == "confirm" then
    assert(page == "confirm")
    if view.rows[view.focus].label == "Confirm" then
      state.phase = "retried"
    end
    select_row(view, "Confirm")
  elseif phase == "retried" then
    if arena.transition then
      return
    end
    assert(arena.world.tick == 0 and not arena.ranked and arena.recording.header.seed == state.seed)
    state.phase = "defeat"
  elseif phase == "defeat" then
    if page ~= "result" then
      -- Run the same normal stage tick and recorder with neutral frames so
      -- the enemy-driven defeat needs tens of drawn frames, not thousands.
      for _ = 1, 60 do
        arena:tick(mapper.empty_frame())
        if arena.world.outcome then
          break
        end
      end
      return
    end
    assert(arena.world.outcome == "defeat" and view.result.players == 2 and not view.result.ranked)
    assert(#menu.store.value.scores[2] == 0)
    snap("result")
    if view.rows[view.focus].label == "Title" then
      state.phase = "scores_link"
    end
    select_row(view, "Title")
  elseif phase == "scores_link" then
    -- A state request is applied on the following app tick.
    if page ~= "title" then
      return
    end
    if view.rows[view.focus].label == "High Scores" then
      state.phase = "scores"
    end
    select_row(view, "High Scores")
  elseif phase == "scores" then
    assert(page == "scores" and #view.board == 0)
    snap("scores")
    tap("escape")
    state.phase = "done"
  elseif phase == "done" then
    assert(page == "title" and not arena)
    print(
      (
        "PRODUCT SMOKE OK title/setup/play/pause/settings/retry/result/scores/title"
        .. " drawcalls=%d canvasswitches=%d"
      ):format(state.drawcalls, state.switches)
    )
    app.exit_code = 0
  end
end

return M
