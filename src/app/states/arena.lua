-- Arena state (G1 arena, G2 terrain arena, G3 showcase): runs the simulation on fixed
-- ticks with live input, records the InputFrames, feeds presentation
-- effects from sim events and hosts the F5 debug tuning editor.
--
-- Debug keys (G2 plan §12, clarification C2):
--   F2  restart (keeps the arena, the F7 level and the F5 copy)
--   F5  tuning editor ([ ] select, - = adjust, Backspace reset); every
--       change restarts the arena with the modified copy and marks
--       recordings debug_tuned
--   F6  switch arena (g2_terrain -> g1_arena -> g3_showcase -> g2_terrain);
--       keeps the F7 level and the F5 copy, restarts
--   F7  players' upgrade level 0 -> 1 -> 2 -> 3 -> 0; restarts the current
--       arena; recorded as player_level, never debug tuning
--   F8  save the recording (arena, arena_id, player_level) to the save
--       directory; the live recording is kept compact by
--       src/app/session_recorder.lua (bounded retained memory, C7)
--   F9  show/hide the debug strip (key help, tick, messages; G3 R2)
--   F10 flash accessibility: full -> reduced -> off -> full (C5, T1;
--       independent control)
--   1   lighting on/off      2  bloom on/off      3  CRT on/off
--   4   all post effects on/off (lights and bloom together)
--   5   lighting preset: subtle -> balanced -> cinematic (R3, C5)
-- The players' level has exactly one control, F7: F5 does not offer it.

local sim = require("src.sim.sim")
local tuning = require("src.sim.tuning")
local level = require("src.sim.level")
local arena_mod = require("src.sim.arena")
local tuning_edit = require("src.app.tuning_edit")
local recorder = require("src.app.session_recorder")
local args = require("src.app.args")
local presentation = require("src.render.presentation")
local fxm = require("src.render.fx")
local post = require("src.render.post")
local lighting = require("config.lighting")

local M = {}

M.ARENAS = args.ARENAS
M.DEFAULT_ARENA = args.DEFAULT_ARENA
M.TITLES = { g1_arena = "G1 ARENA", g2_terrain = "G2 TERRAIN", g3_showcase = "G3 SHOWCASE" }
M.SEED = 1
-- Ticks the F8 save result stays on the HUD.
M.SAVE_STATUS_TTL = 180

-- The next arena in the F6 cycle.
function M.next_arena(name)
  for i, a in ipairs(M.ARENAS) do
    if a == name then
      return M.ARENAS[i % #M.ARENAS + 1]
    end
  end
  return M.ARENAS[1]
end

-- ctx.read_level(name) -> text reads levels/arenas/<name>.lua (the app uses
-- love.filesystem, tests tools/lib/levels); ctx.arena is the initial arena
-- (default g2_terrain).
-- The flash mode after `mode` in the F10 cycle (full -> reduced -> off).
function M.next_flash(mode)
  local modes = fxm.FLASH_MODES
  for i, m in ipairs(modes) do
    if m == mode then
      return modes[i % #modes + 1]
    end
  end
  return modes[1]
end

-- The lighting preset after `name` (key 5).
function M.next_preset(name)
  local order = lighting.order
  for i, n in ipairs(order) do
    if n == name then
      return order[i % #order + 1]
    end
  end
  return order[1]
end

function M.new(ctx)
  local state = {}

  function state:start()
    local active = self.edit:active()
    local built = level.load_arena(self.arena_name, ctx.read_level)
    self.world = sim.new({
      arena = built,
      tuning = active.values,
      seed = M.SEED,
      player_level = self.player_level,
    })
    self.recording = recorder.new({
      name = "arena",
      arena = self.arena_name,
      arena_id = arena_mod.id(built),
      player_level = self.player_level,
      seed = M.SEED,
      tuning_id = active.id,
      tuning_version = active.version,
      debug_tuned = self.edit:modified(),
    })
    self.counts = { shots = 0, cancels = 0, destroyed = 0 }
    -- Derived presentation state (effects, track phases, the terrain
    -- cache's dirty set); never on the world (C8). The presentation RNG is
    -- seeded per arena load, independent of the sim RNG.
    self.pres = presentation.new(self.world, {
      seed = M.SEED,
      flash = self.flash,
      fault_no_recovery = ctx.faults and ctx.faults["no-terrain-recovery"],
    })
  end

  function state:enter()
    self.edit = tuning_edit.new(tuning.load())
    self.arena_name = ctx.arena or M.DEFAULT_ARENA
    self.flash = ctx.flash or "full"
    self.debug_strip = ctx.debug_hud ~= false
    self.hud_preview = ctx.hud_preview == true
    -- post effects (R3): independent toggles; they survive F2/F6/F7
    self.post = post.settings(ctx.post)
    -- F7 level; starts at the committed default (C2), or at a replayed
    -- golden's recorded level (render check)
    self.player_level = self.edit.base.values.arena_player_level
    if ctx.player_level ~= nil then
      self.player_level = ctx.player_level
    end
    self:start()
  end

  function state:tick(frame)
    if frame[1].pause_pressed then
      ctx.quit()
      return
    end
    sim.step(self.world, frame)
    recorder.record(self.recording, frame, self.world)
    self:present(self.world.events:drain())
    local ss = self.save_status
    if ss then
      ss.ttl = ss.ttl - 1
      if ss.ttl <= 0 then
        self.save_status = nil
      end
    end
  end

  -- Presentation update for one sim tick (G3 plan §7.3): HUD counters,
  -- effects and animation from the tick's drained events and the world.
  -- Reads the world, never writes it (tests/app/presentation_purity_spec).
  function state:present(events)
    for _, e in ipairs(events) do
      if e.type == "shot" then
        self.counts.shots = self.counts.shots + 1
      elseif e.type == "bullet_cancel" then
        self.counts.cancels = self.counts.cancels + 1
      elseif e.type == "terrain_destroyed" then
        self.counts.destroyed = self.counts.destroyed + #e.cells
      end
    end
    if ctx.faults and ctx.faults["drop-terrain-event"] and not self.dropped_event then
      -- Debug fault (render-check mutation proof only): the presentation
      -- never sees the first terrain_destroyed event, as if it were lost.
      local kept = {}
      for _, e in ipairs(events) do
        if e.type == "terrain_destroyed" and not self.dropped_event then
          self.dropped_event = true
        else
          kept[#kept + 1] = e
        end
      end
      events = kept
    end
    local fw = self.world
    if ctx.present_extra then
      -- perf stress only: presentation-only events through a read-only
      -- proxy world (src/app/perf.lua); the simulation never sees them
      events, fw = ctx.present_extra(self.world.tick, events, self.world)
    end
    presentation.update(self.pres, events, fw)
  end

  function state:keypressed(key)
    local edit = self.edit
    local changed = false
    if key == "f2" then
      self:start()
    elseif key == "f6" then
      self.arena_name = M.next_arena(self.arena_name)
      self:start()
    elseif key == "f7" then
      self.player_level = (self.player_level + 1) % 4
      self:start()
    elseif key == "f5" then
      edit:toggle()
    elseif key == "f9" then
      self.debug_strip = not self.debug_strip
    elseif key == "f10" then
      -- flash accessibility control (C5, T1): full -> reduced -> off ->
      -- full, independent of every other toggle; it applies at once, also
      -- to effects already running
      self.flash = M.next_flash(self.flash)
      fxm.set_flash(self.pres.fx, self.flash)
    elseif key == "1" then
      self.post.lights = not self.post.lights
    elseif key == "2" then
      self.post.bloom = not self.post.bloom
    elseif key == "3" then
      self.post.crt = not self.post.crt
    elseif key == "4" then
      local on = not (self.post.lights or self.post.bloom)
      self.post.lights, self.post.bloom = on, on
    elseif key == "5" then
      self.post.preset = M.next_preset(self.post.preset)
    elseif key == "f8" then
      -- Save an independent snapshot; the live recording continues as is.
      local path, err = ctx.save_replay(recorder.snapshot(self.recording, self.world))
      if path then
        self.save_status = { ok = true, text = "REPLAY SAVED", ttl = M.SAVE_STATUS_TTL }
        print("arena: recording saved to " .. path)
      else
        self.save_status = { ok = false, text = "REPLAY SAVE FAILED", ttl = M.SAVE_STATUS_TTL }
        print("arena: recording NOT saved: " .. tostring(err))
      end
    elseif edit.open then
      if key == "[" then
        edit:select(-1)
      elseif key == "]" then
        edit:select(1)
      elseif key == "-" then
        changed = edit:adjust(-1)
      elseif key == "=" then
        changed = edit:adjust(1)
      elseif key == "backspace" then
        changed = edit:reset()
      end
    end
    if changed then
      self:start()
    end
  end

  -- The draw input of one frame. `world` (optional) replaces the world for
  -- this frame only: the shader check draws read-only copies (an entity
  -- removed or moved) to prove concealment; the real world is untouched.
  function state:view_model(world)
    return {
      world = world or self.world,
      pres = self.pres,
      counts = self.counts,
      flash = self.flash,
      debug_strip = self.debug_strip,
      hud_preview = self.hud_preview,
      post = self.post,
      edit = self.edit,
      modified = self.edit:modified(),
      save_status = self.save_status,
      title = M.TITLES[self.arena_name],
      probe = self.probe,
    }
  end

  function state:draw()
    require("src.render.arena_view").draw(self:view_model())
  end

  -- Smoke report fields: player positions (u), the state hash and the arena.
  function state:smoke_info()
    local p1, p2 = self.world.tanks[1], self.world.tanks[2]
    return {
      p1 = ("%d,%d"):format(p1.x, p1.y),
      p2 = ("%d,%d"):format(p2.x, p2.y),
      hash = sim.hash(self.world),
      arena = self.arena_name,
    }
  end

  return state
end

return M
