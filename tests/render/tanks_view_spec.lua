-- The tanks painter in play (G3 R1): the real arena app state runs the
-- smoke scripts and golden inputs, draws every tick through a recording
-- love.graphics stub, and the drawn sprites are decoded back to atlas
-- entries. Proves which sprite, direction and track frame each tank shows,
-- where it is drawn, and that a hit dummy shows its hit flash (G3 R2: the
-- dummy is never destroyed; it lights up, 2 ticks on, 2 off, twice).

local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local levels = require("tools.lib.levels")
local args = require("src.app.args")
local arena_state = require("src.app.states.arena")
local replay = require("src.sim.replay")
local layout = require("src.render.layout")
local anim = require("src.render.anim")
local pres = require("config.presentation")
local gfx_stub = require("tests.render.gfx_stub")
local fx = require("src.render.fx")
local arena_view = require("src.render.arena_view")

local function new_state(arena)
  local ctx = {
    arena = arena,
    read_level = levels.read_arena,
    quit = function() end,
    save_replay = function()
      return "mem"
    end,
  }
  local st = arena_state.new(ctx)
  st:enter()
  return st
end

-- True when dummy `id` shows its hit-flash sprite this tick.
local function flashing(st, id)
  return st.world.tanks[id].kind ~= "player" and fx.flashing(st.pres.fx, id)
end

local function expected_sprite(t)
  if t.kind == "player" then
    return "lancer", t.slot == 1 and "p1" or "p2", t.facing
  elseif t.kind == "turret" then
    return "emplacement", "neutral", t.facing
  end
  return "target", "neutral", "up"
end

-- One tick + one draw; returns the decoded sprite draws keyed by tank id.
local function tick_and_draw(st, stub, frame)
  st:tick(frame)
  stub.clear()
  st:draw()
  -- units sprites drawn into the world canvas (the HUD portraits go to the
  -- screen canvas after the post blit)
  local draws = {}
  for _, d in ipairs(stub.sprite_draws(nil, "units")) do
    if d.canvas == arena_view.world_canvas() then
      draws[#draws + 1] = d
    end
  end
  local view = layout.build(st.world, pres.TILE_PX, pres.FIELD_X, pres.FIELD_Y)
  local by_id = {}
  for _, d in ipairs(draws) do
    -- match each draw to the tank whose pixel box it covers
    for _, t in ipairs(view.tanks) do
      if t.x == d.x and t.y == d.y then
        assert.is_nil(by_id[t.id], "two sprites on one tank")
        by_id[t.id] = d
      end
    end
  end
  return by_id, view, draws
end

describe("render tanks painter (R1 sprites in play)", function()
  local stub, restore
  before_each(function()
    stub, restore = gfx_stub.install()
  end)
  after_each(function()
    restore()
  end)

  for _, arena in ipairs({ "g1_arena", "g2_terrain" }) do
    it(arena .. ": every tank is its sprite, at its pixel box, facing and track frame", function()
      local st = new_state(arena)
      local p1_frames, p2_frames = {}, {}
      for tick = 1, 120 do
        local by_id, view, draws = tick_and_draw(st, stub, args.smoke_frame(tick, arena))
        local visible = 0
        for _, t in ipairs(view.tanks) do
          local d = by_id[t.id]
          if flashing(st, t.id) then
            assert.is_nil(d, ("tick %d: tank %d drawn on a hit-flash tick"):format(tick, t.id))
          else
            visible = visible + 1
            assert.is_truthy(d, ("tick %d: tank %d not drawn"):format(tick, t.id))
            local name, variant, dir = expected_sprite(t)
            local frame = anim.track_frame(st.pres.anim, t.id, name == "lancer" and 3 or 1)
            assert.are.same(
              { atlas = "units", name = name, variant = variant, dir = dir, frame = frame },
              d.sprite,
              ("tick %d tank %d"):format(tick, t.id)
            )
            assert.are.equal(4, d.n) -- image, quad, x, y: no rotation, scale or offset
            assert.are.same({ 1, 1, 1, 1 }, d.color)
          end
        end
        assert.are.equal(visible, #draws, "tick " .. tick) -- one units sprite per shown tank
        p1_frames[tick] = by_id[1] and by_id[1].sprite.frame or 0 -- 0: blinking
        p2_frames[tick] = by_id[2] and by_id[2].sprite.frame or 0
      end
      local seen = {}
      for tick = 1, 120 do
        seen[p1_frames[tick]] = true
      end
      assert.is_true(seen[1] and seen[2] and seen[3], "P1's tracks cycle while it drives")
      if arena == "g2_terrain" then
        -- P2 never moves in this script (it shoots its wall): tracks hold
        for tick = 1, 120 do
          assert.are.equal(1, p2_frames[tick])
        end
      end
    end)
  end

  it("g2_terrain: P1's tracks hold while it slides on ice, and move while it drives", function()
    local st = new_state("g2_terrain")
    local prev_frame, prev_y, prev_x
    local skid_moves, drive_changes = 0, 0
    for tick = 1, 120 do
      local p1 = st.world.tanks[1]
      local was_sliding = p1.slide_dir ~= nil
      local frame = args.smoke_frame(tick, "g2_terrain")
      local by_id = tick_and_draw(st, stub, frame)
      local f = by_id[1].sprite.frame
      local moved = prev_x and (p1.x ~= prev_x or p1.y ~= prev_y)
      if moved and (was_sliding or p1.slide_dir) then
        skid_moves = skid_moves + 1
        assert.are.equal(prev_frame, f, "tick " .. tick .. ": frame changed during a slide")
      elseif moved and f ~= prev_frame then
        drive_changes = drive_changes + 1
      end
      prev_frame, prev_x, prev_y = f, p1.x, p1.y
    end
    assert.is_true(skid_moves >= 20, "skid ticks " .. skid_moves) -- the script has two slides
    assert.is_true(drive_changes >= 20, "frame changes while driving " .. drive_changes)
  end)

  it("a hit dummy shows its hit flash (never destroyed) and is drawn again", function()
    local r =
      assert(serialize.decode(assert(fs.read("tests/fixtures/replays/shooting_gallery.lua"))))
    local st = new_state(r.arena)
    local hits, flash_ticks, shown_after = 0, 0, 0
    local prev = {}
    for i, code in ipairs(replay.expand(r.frames)) do
      local by_id, view = tick_and_draw(st, stub, replay.decode_frame(code))
      local fx_draws = stub.sprite_draws(nil, "fx")
      for _, t in ipairs(view.tanks) do
        if t.kind ~= "player" then
          local wt = st.world.tanks[t.id]
          if prev[t.id] and wt.hits > prev[t.id] then
            hits = hits + (wt.hits - prev[t.id])
          end
          prev[t.id] = wt.hits
          local drawn = by_id[t.id] ~= nil
          local flash_drawn = false
          for _, d in ipairs(fx_draws) do
            if d.sprite.name:match("^hitflash_") and d.x == t.x and d.y == t.y then
              flash_drawn = true
              assert.are.equal("hitflash_" .. expected_sprite(t), d.sprite.name)
            end
          end
          assert.are.equal(flashing(st, t.id), flash_drawn, "tick " .. i)
          assert.are_not.equal(drawn, flash_drawn, "tick " .. i) -- exactly one of the two
          if flash_drawn then
            flash_ticks = flash_ticks + 1
          elseif hits > 0 then
            shown_after = shown_after + 1
          end
        end
      end
    end
    assert.is_true(hits > 0, "the golden hits a dummy")
    -- 8-tick flash: 2 on, 2 off, 2 on, 2 off -> 4 flash ticks per hit
    assert.are.equal(4 * hits, flash_ticks)
    assert.is_true(shown_after > 0)
  end)
end)
