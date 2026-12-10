-- The Shovel on screen (G5_PLAN §5.6.7, §8.4, F4): the enclosure table the
-- terrain view uses equals the sim's, terrain_changed events refresh the
-- terrain cache through partial redraws only (the missed-event recovery
-- never fires), and the warning blink is drawn per cell over steel enclosure
-- cells only: never over a gap, a shot-open block or a pending block.

local gfx_stub = require("tests.render.gfx_stub")
local G = require("tests.render.g5_helpers")
local plan = require("src.render.terrain_plan")
local atlas = require("src.render.atlas")
local hq = require("src.sim.hq")
local presentation = require("src.render.presentation")
local terrain_view = require("src.render.terrain_view")

local C = G.CODE
local N = plan.N

local stub, restore
before_each(function()
  stub, restore = gfx_stub.install()
end)
after_each(function()
  restore()
end)

describe("shovel view: the enclosure table", function()
  it("the render-side copy equals hq.ENCLOSURE, block for block", function()
    assert.are.same(hq.ENCLOSURE, plan.ENCLOSURE)
  end)

  it("its 32 cells equal the sim's enclosure cells", function()
    local mine = {}
    for i = 1, #plan.ENCLOSURE do
      local cells = plan.block_cells(i)
      assert.are.equal(4, #cells)
      for _, c in ipairs(cells) do
        mine[#mine + 1] = c
      end
    end
    table.sort(mine)
    assert.are.equal(32, #mine)
    assert.are.same(hq.enclosure_cells(), mine)
  end)
end)

-- A rules-2 world on an empty field with the enclosure cells set to `code`.
local function world_with_enclosure(code)
  local w, built = G.world({ players = 1 })
  for i = 1, #w.cells do
    w.cells[i] = C.empty
  end
  for i = 1, #plan.ENCLOSURE do
    for _, idx in ipairs(plan.block_cells(i)) do
      w.cells[idx] = code
    end
  end
  return w, built
end

local function set_blocks(w, state)
  for i = 1, 8 do
    w.prog.shovel.blocks[i] = state
  end
end

-- The warning cells the animated batch holds: brick-look operations of the
-- terrain atlas, decoded to cell indices (they are the only brick sprites
-- in the animated layer, which draws water and glints).
local function warning_cells(st)
  local meta = atlas.get(atlas.TERRAIN).meta
  local r = meta.sprites.brick.rects.classic.up[1]
  local out = {}
  for _, item in ipairs(st.pres.terrain.anim.items) do
    local q, x, y = item[1], item[2], item[3]
    if q.x >= r[1] and q.y >= r[2] and q.w == 6 and q.h == 6 then
      local sx, sy = q.x - r[1], q.y - r[2]
      if sx < 312 and sy < 312 and sx == x and sy == y then
        out[#out + 1] = (y / 6) * N + x / 6 + 1
      end
    end
  end
  table.sort(out)
  return out
end

-- Draws tick `tick` with the shovel `left` ticks from expiry.
local function draw_at(w, st, tick, left)
  w.tick = tick
  w.prog.shovel.left = left
  G.draw(stub, st)
  return warning_cells(st)
end

describe("shovel view: the warning blink (F4: only over steel)", function()
  it("blinks the whole steel enclosure in the last 180 ticks, never before or after", function()
    local w = world_with_enclosure(C.steel)
    set_blocks(w, "steel")
    local st = G.state(w)
    assert.are.equal(32, #draw_at(w, st, 12, 100)) -- brick phase of the blink
    assert.are.equal(0, #draw_at(w, st, 0, 100)) -- steel phase: the cache shows
    assert.are.equal(0, #draw_at(w, st, 12, 181)) -- not yet in the window
    assert.are.equal(0, #draw_at(w, st, 12, 0)) -- expired
  end)

  it("draws every warning cell over a cell that is steel in the world", function()
    local w = world_with_enclosure(C.steel)
    set_blocks(w, "steel")
    -- a mix: shot-open cells, an empty block, pending blocks with steel,
    -- brick and empty cells
    local b = plan.block_cells
    w.cells[b(1)[1]] = C.empty -- one cell of a steel block shot open
    w.cells[b(1)[4]] = C.empty
    for _, idx in ipairs(b(2)) do
      w.cells[idx] = C.empty -- a steel block shot open entirely
    end
    w.prog.shovel.blocks[3] = "wait_steel"
    for _, idx in ipairs(b(3)) do
      w.cells[idx] = C.brick -- never became steel
    end
    w.prog.shovel.blocks[4] = "wait_brick" -- expiry deferred: cells still steel
    w.prog.shovel.blocks[5] = "wait_steel"
    for _, idx in ipairs(b(5)) do
      w.cells[idx] = C.empty -- a gap with a tank parked in it
    end
    w.prog.shovel.blocks[6] = "idle"
    local st = G.state(w)
    local drawn = draw_at(w, st, 12, 90)
    assert.is_true(#drawn > 0)
    for _, idx in ipairs(drawn) do
      assert.are.equal(C.steel, w.cells[idx], "warning over a non-steel cell " .. idx)
      local owner
      for i = 1, 8 do
        for _, c in ipairs(b(i)) do
          if c == idx then
            owner = i
          end
        end
      end
      assert.are.equal("steel", w.prog.shovel.blocks[owner], "warning over a pending or idle block")
    end
    -- exactly: blocks 7 and 8 whole (8 cells) and the two intact cells of block 1
    assert.are.equal(10, #drawn)
  end)

  it("is empty for a gap, a pending block and an idle block on their own", function()
    for _, state in ipairs({ "idle", "wait_steel", "wait_brick" }) do
      local w = world_with_enclosure(C.steel)
      set_blocks(w, state)
      assert.are.equal(0, #draw_at(w, G.state(w), 12, 90), state)
    end
    local w = world_with_enclosure(C.empty)
    set_blocks(w, "steel")
    assert.are.equal(0, #draw_at(w, G.state(w), 12, 90))
  end)

  it("honours the flash mode: reduced blinks slower, off never draws it", function()
    local w = world_with_enclosure(C.steel)
    set_blocks(w, "steel")
    local full = G.state(w, { flash = "full" })
    local reduced = G.state(w, { flash = "reduced" })
    local off = G.state(w, { flash = "off" })
    assert.are.equal(32, #draw_at(w, full, 12, 90))
    assert.are.equal(0, #draw_at(w, reduced, 12, 90)) -- reduced is still in its steel phase
    assert.are.equal(32, #draw_at(w, reduced, 30, 90))
    for tick = 0, 60 do
      assert.are.equal(0, #draw_at(w, off, tick, 90))
    end
  end)

  it("a rules-1 world and an arena draw no warning", function()
    local w = G.world({ players = 1, rules = 1 })
    local st = G.state(w)
    G.draw(stub, st)
    assert.are.equal(0, #warning_cells(st))
  end)

  it("adds no draw call: the blink joins the existing animated batch", function()
    local w = world_with_enclosure(C.steel)
    set_blocks(w, "steel")
    local st = G.state(w)
    w.prog.shovel.left = 0
    G.draw(stub, st) -- the first frame also builds the cache
    G.draw(stub, st)
    local before = #stub.draws_of("SpriteBatch")
    draw_at(w, st, 12, 90)
    assert.are.equal(before, #stub.draws_of("SpriteBatch"))
  end)
end)

describe("shovel view: the terrain cache follows terrain_changed (no wholesale rebuild)", function()
  local function change(w, cause, to, idxs, events)
    local want = to == "steel" and C.steel or C.brick
    for _, i in ipairs(idxs) do
      w.cells[i] = want
    end
    events[#events + 1] = { type = "terrain_changed", cause = cause, to = to, cells = idxs }
    return events
  end

  local function block_events(w, cause, to, only)
    local events = {}
    for i = 1, 8 do
      if not only or only[i] then
        change(w, cause, to, plan.block_cells(i), events)
      end
    end
    return events
  end

  -- one tick: events -> presentation update -> a drawn frame's sync
  local function tick(w, st, events)
    w.tick = w.tick + 1
    presentation.update(st.pres, events, w)
    terrain_view.sync(st.pres.terrain, stub.love.graphics, w.cells)
  end

  local function recovered(st)
    return st.pres.terrain.stats.recovered
  end

  it("fortify, retry, refresh, a star-3 breach, expiry and a restart never recover", function()
    local w, built = G.world({ players = 1 })
    local st = G.state(w, { built = built })
    terrain_view.sync(st.pres.terrain, stub.love.graphics, w.cells)
    assert.are.equal(1, st.pres.terrain.stats.full)
    local tv = st.pres.terrain

    -- fortify (pickup): the four blocks that are free turn steel at once,
    -- the rest wait (a tank stands in them), then retry later
    local free = { true, true, true, true, false, false, true, true }
    tick(w, st, block_events(w, "shovel", "steel", free))
    assert.are.equal(0, recovered(st))
    assert.are.same({}, plan.diff(tv.drawn, w.cells))

    -- retry: the waiting blocks turn steel
    tick(w, st, block_events(w, "shovel", "steel", { [5] = true, [6] = true }))
    assert.are.equal(0, recovered(st))

    -- a star-3 player shoots two cells of a steel plate open (steel
    -- terrain_destroyed: the whole plate and its neighbourhood redraw)
    local plate = plan.block_cells(2)
    w.cells[plate[1]], w.cells[plate[2]] = C.empty, C.empty
    tick(w, st, {
      {
        type = "terrain_destroyed",
        terrain = "steel",
        bullet = 1,
        cells = { plate[1], plate[2] },
      },
    })
    assert.are.equal(0, recovered(st))
    assert.are.same({}, plan.diff(tv.drawn, w.cells))

    -- refresh: a second pickup repairs only the two cells that changed
    tick(w, st, change(w, "shovel", "steel", { plate[1], plate[2] }, {}))
    assert.are.equal(0, recovered(st))
    assert.are.same({}, plan.diff(tv.drawn, w.cells))

    -- expiry: every block back to fresh brick
    tick(w, st, block_events(w, "shovel_end", "brick"))
    assert.are.equal(0, recovered(st))
    assert.are.same({}, plan.diff(tv.drawn, w.cells))
    assert.are.equal(1, tv.stats.full) -- the cache was never rebuilt wholesale
    assert.is_true(tv.stats.partial >= 4)

    -- a stage restart: a new presentation state of a new world
    local w2, built2 = G.world({ players = 1, stage = 2 })
    local st2 = G.state(w2, { built = built2 })
    terrain_view.sync(st2.pres.terrain, stub.love.graphics, w2.cells)
    tick(w2, st2, block_events(w2, "shovel", "steel"))
    tick(w2, st2, block_events(w2, "shovel_end", "brick"))
    assert.are.equal(0, recovered(st2))
  end)

  it("the safety net still fires for a change that arrives without its event", function()
    local w, built = G.world({ players = 1 })
    local st = G.state(w, { built = built })
    terrain_view.sync(st.pres.terrain, stub.love.graphics, w.cells)
    for _, idx in ipairs(plan.block_cells(1)) do
      w.cells[idx] = C.steel
    end
    tick(w, st, {}) -- no event
    assert.are.equal(1, recovered(st))
  end)

  it("a fortified block does not make its brick neighbours look broken", function()
    local w = G.world({ players = 1 })
    for i = 1, #w.cells do
      w.cells[i] = C.empty
    end
    local cb = plan.block_cells(1) -- cells (22..23, 46..47)
    local neighbour = 46 * N + 21 + 1 -- (21, 46): the brick left of the block
    for _, idx in ipairs(cb) do
      w.cells[idx] = C.brick
    end
    w.cells[neighbour] = C.brick
    local st = G.state(w)
    terrain_view.sync(st.pres.terrain, stub.love.graphics, w.cells)
    tick(w, st, change(w, "shovel", "steel", cb, {}))
    local chip, edge = plan.brick_sides(w.cells, st.pres.terrain.orig, 21, 46)
    assert.are.same({}, chip) -- the steel plate is not a destroyed wall
    assert.is_truthy(table.concat(edge, ","):find("e", 1, true))
    -- and the restored brick looks like the brick it was
    tick(w, st, change(w, "shovel_end", "brick", cb, {}))
    chip = plan.brick_sides(w.cells, st.pres.terrain.orig, 21, 46)
    assert.are.same({}, chip)
  end)
end)
