-- Presentation effects (G3_PLAN §13.1, §13.2; clarifications C3, C5).
-- Unit tests of the particle pool and caps, and scenario tests that drive
-- the real simulation with InputFrames and assert the effects at the
-- right pixel positions: a shot into brick (debris and rubble at the
-- destroyed cells), a level-3 shot into steel (sparks at the plate), a
-- dummy hit (hit flash and sparks, never an explosion), a player hit by the
-- turret (explosion and scorch at its box, then the respawn effect), forest
-- concealment of every particle, and reduced flash.

local fx = require("src.render.fx")
local conceal = require("src.render.conceal")
local presentation = require("src.render.presentation")
local layout = require("src.render.layout")
local terrain = require("src.sim.terrain")
local sim = require("src.sim.sim")
local H = require("tests.sim.helpers")

local C = terrain.CODE

local function frames(p1dir, p1fire)
  return {
    { dir = p1dir, fire = p1fire or false, fire_pressed = p1fire or false, pause_pressed = false },
    { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  }
end

local function active(st, pred)
  local out = {}
  for _, p in ipairs(st.pool) do
    if p.on and (not pred or pred(p)) then
      out[#out + 1] = p
    end
  end
  return out
end

-- Runs `n` ticks of the sim with presentation attached; `frame(tick)`
-- gives the InputFrame. Returns the presentation state and every tick's
-- events.
local function run(w, p, n, frame)
  local log = {}
  for k = 1, n do
    sim.step(w, frame(k))
    local events = w.events:drain()
    log[#log + 1] = events
    presentation.update(p, events, w)
  end
  return log
end

describe("render.fx pool", function()
  it("preallocates CAP slots, reuses them and drops spawns beyond the cap", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    local st = fx.new(1)
    local pool = st.pool
    local slots = {}
    for i = 1, fx.CAP do
      slots[i] = pool[i]
    end
    local burst = {}
    for k = 1, 60 do
      burst[k] = { type = "bullet_cancel", a = k, b = k + 100, x = 1600, y = 1600 }
    end
    fx.update(st, burst, w)
    assert.are.equal(fx.CAP, st.stats.active) -- capped
    assert.is_true(st.stats.dropped > 0)
    for i = 1, fx.CAP do
      assert.are.equal(slots[i], pool[i]) -- the same tables: no allocation
    end
    for _ = 1, 60 do
      fx.update(st, {}, w)
    end
    assert.are.equal(0, st.stats.active)
    fx.update(st, { burst[1] }, w)
    assert.is_true(st.stats.active > 0) -- slots are reused
    for i = 1, fx.CAP do
      assert.are.equal(slots[i], pool[i])
    end
  end)

  it("caps an explosion and a destruction event", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    local st = fx.new(1)
    fx.update(
      st,
      { { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 0, y = 0 } },
      w
    )
    -- flash, fireball, smoke, debris and embers ask for more than the cap
    assert.are.equal(fx.EXPLOSION_CAP, st.stats.spawned)
    local st2 = fx.new(1)
    local many = {}
    for i = 1, 40 do
      many[i] = i
    end
    fx.update(
      st2,
      { { type = "terrain_destroyed", terrain = "brick", bullet = 1, cells = many } },
      w
    )
    local chunks = active(st2, function(p)
      return p.sprite == "chunk"
    end)
    assert.are.equal(12, #chunks) -- the documented debris cap per event
    assert.are.equal(12, fx.DEBRIS_CAP)
    assert.are.equal(40, fx.EXPLOSION_CAP)
    assert.are.equal(320, fx.CAP)
    local decals = 0
    for _, d in ipairs(st2.decals) do
      decals = decals + (d.on and 1 or 0)
    end
    assert.are.equal(40, decals) -- one rubble decal per destroyed cell
  end)

  it("is a function of the ticks and events only (same inputs, same state)", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    local function go()
      local st = fx.new(7)
      local trace = {}
      for k = 1, 30 do
        local ev = k == 3 and { { type = "bullet_cancel", a = 1, b = 2, x = 900, y = 900 } } or {}
        fx.update(st, ev, w)
        for _, p in ipairs(active(st)) do
          local x, y = fx.position(p)
          trace[#trace + 1] = ("%d:%s:%s:%d:%s:%s"):format(k, p.sprite, p.variant, p.frame, x, y)
        end
      end
      return table.concat(trace, "|")
    end
    assert.are.equal(go(), go())
  end)

  it("reduced flash never draws the explosion flash or the first bright frames", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    local st = fx.new(1, { flash = "reduced" })
    fx.update(st, {
      { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 0, y = 0 },
      { type = "shot", tank = 2, bullet = 3, dir = "up", x = 3000, y = 3000 },
      { type = "bullet_cancel", a = 4, b = 5, x = 1000, y = 1000 },
    }, w)
    local drawn = {}
    for _ = 1, 40 do
      for _, p in ipairs(active(st)) do
        local f = fx.draw_frame(st, p)
        if f then
          drawn[p.sprite .. ":" .. f] = true
          assert.are_not.equal("flash", p.sprite)
          if p.sprite == "muzzle" or p.sprite == "cancel" then
            assert.is_true(f >= 2) -- never the full-bright first frame
          elseif p.sprite == "fireball" then
            assert.is_true(f >= 3) -- never the white-hot frames
          end
        end
      end
      fx.update(st, {}, w)
    end
    assert.is_true(drawn["muzzle:2"] and drawn["cancel:2"] and drawn["fireball:3"])
    local full = fx.new(1)
    fx.update(
      full,
      { { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 0, y = 0 } },
      w
    )
    local flash = active(full, function(p)
      return p.sprite == "flash"
    end)
    assert.are.equal(1, #flash)
    assert.are.equal(1, fx.draw_frame(full, flash[1]))
  end)
end)

describe("render.conceal", function()
  it("classifies boxes as hidden, partial or visible against forest cells", function()
    local cells = {}
    for i = 1, 52 * 52 do
      cells[i] = C.empty
    end
    for r = 10, 13 do
      for c = 10, 13 do
        cells[r * 52 + c + 1] = C.forest
      end
    end
    assert.are.equal("hidden", conceal.classify(cells, 60, 60, 24, 24))
    assert.are.equal("partial", conceal.classify(cells, 50, 60, 24, 24))
    assert.are.equal("visible", conceal.classify(cells, 0, 0, 24, 24))
    assert.are.equal("visible", conceal.classify(cells, -10, -10, 5, 5)) -- outside the field
  end)
end)

describe("effects in play (scenarios driven by InputFrames)", function()
  it("a shot into brick: debris and rubble at the destroyed cells' pixel positions", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    H.fill(w, 24, 30, 27, 33, "brick") -- a tile of brick right above P1
    local p = presentation.new(w)
    local log = run(w, p, 40, function(k)
      return frames(nil, k == 1)
    end)
    local destroyed
    for _, events in ipairs(log) do
      for _, e in ipairs(events) do
        if e.type == "terrain_destroyed" then
          destroyed = destroyed or e
        end
      end
    end
    assert.is_truthy(destroyed, "the shot destroyed brick")
    local want = {}
    for _, i in ipairs(destroyed.cells) do
      want[((i - 1) % 52) * 6 .. "," .. math.floor((i - 1) / 52) * 6] = true
    end
    local rubble = 0
    for _, d in ipairs(p.fx.decals) do
      if d.on and d.sprite == "rubble" then
        assert.is_true(want[d.x .. "," .. d.y], "rubble at a destroyed cell")
        rubble = rubble + 1
      end
    end
    assert.are.equal(#destroyed.cells, rubble)
    -- debris chunks flew from those cells (spawned there, inside the cell)
    assert.is_true(p.fx.stats.spawned >= #destroyed.cells)
    -- the terrain view marked them and their neighbourhood dirty
    for _, i in ipairs(destroyed.cells) do
      assert.is_true(p.terrain.dirty[i])
    end
  end)

  it("a level-3 shot into steel: cool sparks and metal debris at the plate", function()
    local w = H.world({
      arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })),
      player_level = 3,
    })
    H.fill(w, 24, 30, 27, 33, "steel")
    local p = presentation.new(w)
    local seen_metal, seen_cool = false, false
    for k = 1, 30 do
      sim.step(w, frames(nil, k == 1))
      local events = w.events:drain()
      presentation.update(p, events, w)
      for _, q in ipairs(active(p.fx)) do
        if q.sprite == "chunk" and q.variant == "metal" then
          seen_metal = true
          local x, y = fx.position(q)
          assert.is_true(
            x >= 24 * 6 - 30 and x <= 28 * 6 + 30 and y >= 30 * 6 - 30 and y <= 34 * 6 + 30
          )
        end
        if q.sprite == "dot" and (q.variant == "foam" or q.variant == "water5") then
          seen_cool = true
        end
      end
    end
    assert.is_true(seen_metal)
    assert.is_true(seen_cool)
  end)

  it("a dummy hit shows a hit flash and sparks, never an explosion", function()
    -- the target dummy straight above P1
    local w = H.world({
      arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 }, { { "target", 12, 10 } })),
    })
    local p = presentation.new(w)
    local hit_tick
    for k = 1, 90 do
      sim.step(w, frames(nil, k == 1))
      local events = w.events:drain()
      presentation.update(p, events, w)
      for _, e in ipairs(events) do
        if e.type == "tank_hit" then
          hit_tick = hit_tick or k
          assert.is_true(fx.flashing(p.fx, e.tank))
        end
      end
      for _, q in ipairs(active(p.fx)) do
        assert.are_not.equal("fireball", q.sprite)
        assert.are_not.equal("flash", q.sprite)
      end
    end
    assert.is_truthy(hit_tick, "the dummy was hit")
    assert.are.equal(1, w.tanks[3].hits)
    assert.is_true(w.tanks[3].present) -- never destroyed
  end)

  it(
    "a player hit by a bullet: explosion and scorch at its box, then the respawn effect",
    function()
      local w = H.world({
        arena = H.arena_data({}, H.entities({ 12, 20 }, { 24, 0 }, { { "turret", 0, 0 } })),
      })
      -- a turret (enemy-faction) bullet flying down at P1
      H.add_bullet(w, 3, 12 * 128 + 112, 18 * 128, "down", 17)
      local p = presentation.new(w)
      local box_x, box_y = layout.px(w.tanks[1].x, 24), layout.px(w.tanks[1].y, 24)
      local exploded, respawned = false, false
      for _ = 1, 30 do
        sim.step(w, frames(nil, false))
        local events = w.events:drain()
        presentation.update(p, events, w)
        for _, e in ipairs(events) do
          if e.type == "tank_hit" and e.tank == 1 and not e.friendly then
            exploded = true
            local fire = active(p.fx, function(q)
              return q.sprite == "fireball"
            end)
            assert.are.equal(1, #fire)
            local fx_x = math.floor(fire[1].x / fx.SUB) + fx.BLAST_PX / 2
            local fx_y = math.floor(fire[1].y / fx.SUB) + fx.BLAST_PX / 2
            assert.are.same({ box_x + 12, box_y + 12 }, { fx_x, fx_y })
            local scorch
            for _, d in ipairs(p.fx.decals) do
              if d.on and d.sprite == "scorch" then
                scorch = d
              end
            end
            assert.are.same({ box_x, box_y }, { scorch.x, scorch.y })
          elseif e.type == "tank_respawn" and e.tank == 1 then
            respawned = true
            local sp = active(p.fx, function(q)
              return q.sprite == "spawn"
            end)
            assert.are.equal(1, #sp)
          end
        end
      end
      assert.is_true(exploded, "P1 was hit")
      assert.is_true(respawned, "P1 respawned")
    end
  )

  it("forest: particles of a visible source that drift under the canopy go below it", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    H.fill(w, 28, 34, 37, 49, "forest") -- right next to P1 (cells 24..27 x 40..43)
    local t = w.tanks[1]
    assert.are.equal("visible", conceal.classify(w.cells, 144, 240, 24, 24))
    local st = fx.new(5)
    local below, above = 0, 0
    for k = 1, 60 do
      local ev = {}
      if k == 1 then
        ev[1] = {
          type = "tank_hit",
          tank = 1,
          by = 2,
          bullet = 1,
          friendly = false,
          x = t.x + 128,
          y = t.y + 256,
        }
      end
      fx.update(st, ev, w)
      for _, q in ipairs(active(st)) do
        local x, y = fx.position(q)
        if x then
          assert.is_false(q.concealed) -- a visible source
          local cls = conceal.classify(w.cells, x, y, q.w, q.h)
          if q.layer == "above" then
            above = above + 1
            assert.are.equal("visible", cls) -- never over a canopy pixel
          else
            assert.are.equal("below", q.layer)
            assert.are_not.equal("visible", cls)
            below = below + 1
          end
        end
      end
    end
    assert.is_true(below > 0, "non-vacuous: explosion particles reached the forest")
    assert.is_true(above > 0, "and the rest stayed above it")
  end)

  it("forest: no particle of a hidden source is ever drawn above the canopy", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    H.fill(w, 16, 30, 35, 51, "forest") -- P1 deep inside a forest
    local p = presentation.new(w)
    local below, above = 0, 0
    for k = 1, 60 do
      sim.step(w, frames(k > 20 and "left" or nil, k == 1 or k == 30))
      local events = w.events:drain()
      presentation.update(p, events, w)
      for _, q in ipairs(active(p.fx)) do
        local x, y = fx.position(q)
        if x then
          local cls = conceal.classify(w.cells, x, y, q.w, q.h)
          if q.layer == "above" then
            above = above + 1
            assert.are.equal("visible", cls) -- only clear of every canopy cell
          else
            below = below + 1
          end
        end
      end
    end
    assert.is_true(below > 0, "the muzzle flash under the canopy is drawn below it")
  end)
end)
