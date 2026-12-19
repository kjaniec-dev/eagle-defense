-- In both trees run the real app and actual stage build/profile hooks.
-- The short fixture only skips preceding engagements of the successor workload.
local App = require("src.app.app")
local args = require("src.app.args")
local terrain = require("src.sim.terrain")
local stage_helpers = require("tests.sim.stage_helpers")
local idle = require("src.input.mapper").empty_frame()
local switch = os.getenv("EAGLE_MEASURE_WORKLOAD") or "entry"
local candidate = os.getenv("EAGLE_MEASURE_FLAVOR") == "candidate"
local start = switch == "cross" and 10 or switch == "same" and 9 or 1
local common = { "--window=640x360", "--vsync=off", "--debug-hud=off", "--restart-profile" }

local function last_engagement(world)
  local function empty(c, r)
    for y = r, r + 3 do
      for x = c - 1, c + 3 do
        if world.cells[y * 52 + x + 1] ~= terrain.EMPTY then return false end
      end
    end
    return true
  end
  for r = 0, 40 do
    for c = 1, 45 do
      if empty(c, r) then
        local sp = world.spawner
        stage_helpers.skip_roster(world, #sp.roster - sp.next)
        local e = stage_helpers.enemy(world, sp.roster[sp.next], c * 64, r * 64)
        e.hp = 1
        stage_helpers.player_bullet(world, 1, e.x + 5, e.y + 100, "right", 17)
        return
      end
    end
  end
  error("No fixture lane")
end

function love.run()
  io.stdout:setvbuf("no")
  love.errorhandler = function(message)
    print(debug.traceback(tostring(message), 2))
    return function() return 1 end
  end
  if candidate then
    args.product = function() return true end -- enable opt-in phase logging on this test copy
  else
    common[#common + 1] = "--stage=" .. start
    common[#common + 1] = "--players=2"
  end
  love.filesystem.setIdentity("eagle-defense-g8-measure")
  App.load(common)
  local started, phase = false, "entry"
  local frame_count, max_frame, max_update, max_draw = 0, 0, 0, 0
  local stage_ready, candidate_card_frames, last_stats, heap_start, heap_end
  love.event.pump()
  love.event.clear()
  return function()
    love.event.pump()
    love.event.clear()
    local tick = App.machine.current_name == "arena" and App.machine.current
    if candidate and not started then
      App.machine:flush()
      App.product.players = 2
      if start > 1 then
        App.product.store:mutate(function(prof)
          return App.product.store.model.install(prof, 2, start)
        end)
      end
      App.product:start(start == 1)
      started = true
    end
    local measure = phase == "tally" or phase == "action" or phase == "measure"
    local t0 = love.timer.getTime()
    if phase == "action" then
      if switch == "retry" then
        if candidate then
          App.product:pause(tick)
          App.product.stack = {}
          tick:product_retry()
        else
          tick:keypressed("f2")
        end
      else
        if candidate then tick:product_continue() else tick:continue() end
      end
      phase = "measure"
    end
    App.frame(1 / 60)
    if candidate and App.machine.current.transition then
      candidate_card_frames = (candidate_card_frames or 0) + 1
    end
    local t1 = love.timer.getTime()
    App.draw()
    local t2 = love.timer.getTime()
    last_stats = love.graphics.getStats()
    love.graphics.present()
    local t3 = love.timer.getTime()
    if switch == "entry" or measure or phase == "steady" then
      frame_count = frame_count + 1
      max_update = math.max(max_update, t1 - t0)
      max_draw = math.max(max_draw, t2 - t1)
      max_frame = math.max(max_frame, t3 - t0)
    end
    tick = App.machine.current
    if phase == "entry" and tick.world and not tick.transition then
      if switch == "entry" then
        phase = "done"
      elseif switch == "steady" then
        phase = "steady"
      elseif tick.world.tick >= 12 then
        if switch == "retry" then
          stage_ready, phase = tick.world, "action"
        else
          stage_ready, phase = tick.world, "tally"
          if tick.world.spawner.marker then
            tick.world.spawner.next = tick.world.spawner.marker.roster
            tick.world.spawner.marker = nil
          end
          last_engagement(tick.world)
          for _ = 1, tick.world.tuning.stage_clear_delay + 2 do
            tick:tick(idle)
            if tick.phase == "tally" then break end
          end
          assert(tick.phase == "tally", "fixture did not clear: " .. tick.world.spawner.destroyed)
        end
        candidate_card_frames = 0
      end
    elseif phase == "steady" then
      if tick.world.tick == 120 or tick.world.tick == 480 then
        collectgarbage("collect")
        collectgarbage("collect")
        if tick.world.tick == 120 then
          heap_start = collectgarbage("count")
        else
          heap_end = collectgarbage("count")
          phase = "done"
        end
      end
    elseif phase == "tally" and tick.overlay.ready then
      phase = "action"
    elseif phase == "measure" and tick.world ~= stage_ready and not tick.transition then
      phase = "done"
    end
    if phase == "done" then
      if heap_end then
        print(("RETAINED_HEAP start=%.2fKiB end=%.2fKiB delta=%.2fKiB ticks=120..480")
          :format(heap_start, heap_end, heap_end - heap_start))
      end
      print(("WORKLOAD %s stage=%02d hash=%s frames=%d card=%d max_frame=%.2fms max_update=%.2fms "
        .. "max_draw=%.2fms drawcalls=%d canvas_switches=%d"):format(switch, tick.stage,
        tick:smoke_info().hash, frame_count, candidate_card_frames or 0, 1000 * max_frame,
        1000 * max_update, 1000 * max_draw, last_stats.drawcalls, last_stats.canvasswitches))
      App.audio.quit()
      return 0
    end
  end
end
