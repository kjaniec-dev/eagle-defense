-- The Shovel (G5_PLAN §5.6, §5.8, §10 C3; GAME_DESIGN §10 invariant 9):
-- the 32-cell enclosure, fortify, expiry, deferral by a parked tank, the
-- one-state-per-block transition table, repeated pickups, bullets around a
-- conversion, the warning, and the amended terrain invariant 9.
--
-- Scenarios drive sim.step with InputFrames; S.run asserts every invariant
-- (3, 4, 9, 11-13, the shovel state invariants) after every tick. `watch`
-- adds a per-tick check of the §5.6.2 transition table on top of it.

local sim = require("src.sim.sim")
local hq = require("src.sim.hq")
local shovel = require("src.sim.shovel")
local terrain = require("src.sim.terrain")
local world = require("src.sim.world")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local fs = require("tools.lib.fs")
local powerups = require("src.sim.powerups")
local rng_mod = require("src.core.rng")
local S = require("tests.sim.stage_helpers")
local H = S.H

local TU = H.tuning()
local D, WARN = TU.shovel_ticks, TU.shovel_warning_ticks
local STEEL, BRICK, EMPTY = terrain.CODE.steel, terrain.CODE.brick, terrain.EMPTY

-- A tank box that overlaps block 1 (cells x 22-23, y 46-47) and nothing else
-- of the enclosure.
local GAP1_X, GAP1_Y = 1280, 2816

local function stage(opts)
  opts = opts or {}
  opts.rules = 2
  if opts.spawner == nil then
    opts.spawner = false
  end
  return S.world(opts)
end

local function of(events, kind)
  return H.of_type(events, kind)
end

local function blk(i)
  local _, _, cells = shovel.block(i)
  return cells
end

local function set_block(w, i, code)
  for _, c in ipairs(blk(i)) do
    w.cells[c] = code
  end
end

local function block_is(w, i, code)
  for _, c in ipairs(blk(i)) do
    if w.cells[c] ~= code then
      return false
    end
  end
  return true
end

local function enclosure_is(w, code)
  for _, c in ipairs(hq.enclosure_cells()) do
    if w.cells[c] ~= code then
      return false
    end
  end
  return true
end

local function same8(state)
  return { state, state, state, state, state, state, state, state }
end

local function states(w)
  local out = {}
  for i = 1, 8 do
    out[i] = w.prog.shovel.blocks[i]
  end
  return out
end

-- Empties every cell under the 256 u box at (x, y) (test construction).
local function clear_box(w, x, y)
  for r = math.floor(y / 64), math.floor((y + 255) / 64) do
    for c = math.floor(x / 64), math.floor((x + 255) / 64) do
      w.cells[H.idx(c, r)] = EMPTY
    end
  end
end

-- Puts tank t at (x, y) over emptied cells (test construction).
local function park(w, t, x, y)
  clear_box(w, x, y)
  t.x, t.y = x, y
end

local function fire()
  return H.frame({ press = true })
end

local function pick_up(w, t, frame)
  powerups.place(w, "shovel", t.x, t.y)
  return S.run(w, 1, frame)
end

-- The legal block transitions of one tick (G5_PLAN §5.6.2), given the tick's
-- facts: `picked` (a Shovel pickup ran in phase 1), `expired` (left reached
-- 0 in 6.4), `left` (after the tick).
local LEGAL = {
  idle = { idle = true },
  steel = { steel = true, idle = "expiry", wait_brick = "expiry" },
  wait_steel = { wait_steel = true, steel = "retry", idle = "expiry", wait_brick = "expiry" },
  wait_brick = { wait_brick = true, idle = true },
}

local function check_transitions(before, w, events)
  local picked = false
  for _, e in ipairs(events) do
    picked = picked or (e.type == "powerup_taken" and e.kind == "shovel")
  end
  local sh = w.prog.shovel
  local expired = before.left > 0 and sh.left == 0
  for i = 1, 8 do
    local from, to = before.blocks[i], sh.blocks[i]
    local what = ("tick %d block %d: %s -> %s"):format(w.tick, i, from, to)
    if picked then
      assert(to == "steel" or to == "wait_steel", what .. " (pickup)")
    else
      local rule = LEGAL[from][to]
      assert(rule, what .. " is not in the table")
      if rule == "expiry" then
        assert(expired, what .. " outside the expiry tick")
      elseif rule == "retry" then
        assert(sh.left > 0, what .. " after the expiry")
      end
    end
  end
  for _, e in ipairs(of(events, "terrain_changed")) do
    assert(e.cause == "shovel" or e.cause == "shovel_end", "terrain_changed cause " .. e.cause)
    assert(e.to == (e.cause == "shovel" and "steel" or "brick"))
    local owner
    for i = 1, 8 do
      local set = {}
      for _, c in ipairs(blk(i)) do
        set[c] = true
      end
      if set[e.cells[1]] then
        owner = i
        for k, c in ipairs(e.cells) do
          assert(set[c], "an event spans two blocks")
          assert(k == 1 or e.cells[k - 1] < c, "cells not ascending")
        end
      end
    end
    assert(owner, "terrain_changed outside the enclosure")
  end
end

-- S.run one tick at a time with the transition table checked after each.
local function watch(w, n, frame_of)
  local all = {}
  for _ = 1, n do
    local sh = w.prog.shovel
    local before = { left = sh.left, blocks = states(w) }
    local events = S.run(w, 1, frame_of)
    check_transitions(before, w, events)
    for _, e in ipairs(events) do
      all[#all + 1] = e
    end
  end
  return all
end

-- Watches until pred(w) holds (at most `limit` ticks); returns the events
-- and the tick count.
local function watch_until(w, pred, limit, frame_of)
  local all, n = {}, 0
  while not pred(w) do
    assert(n < limit, "condition not reached in " .. limit .. " ticks")
    n = n + 1
    for _, e in ipairs(watch(w, 1, frame_of)) do
      all[#all + 1] = e
    end
  end
  return all, n
end

-- The effect_expired events of the Shovel (shields expire too).
local function shovel_expiries(events)
  local out = {}
  for _, e in ipairs(of(events, "effect_expired")) do
    if e.effect == "shovel" then
      out[#out + 1] = e
    end
  end
  return out
end

describe("the enclosure (G5_PLAN §5.6.1)", function()
  -- (x0, x1, y0, y1) in cells, in the order of the plan's table
  local TABLE = {
    { 22, 23, 46, 47 },
    { 24, 25, 46, 47 },
    { 26, 27, 46, 47 },
    { 28, 29, 46, 47 },
    { 22, 23, 48, 49 },
    { 28, 29, 48, 49 },
    { 22, 23, 50, 51 },
    { 28, 29, 50, 51 },
  }

  local function table_cells(row)
    local out = {}
    for y = row[3], row[4] do
      for x = row[1], row[2] do
        out[#out + 1] = H.idx(x, y)
      end
    end
    return out
  end

  it("is exactly the 32 cells of hq.ENCLOSURE, block by block", function()
    local all = {}
    for i, row in ipairs(TABLE) do
      local want = table_cells(row)
      assert.are.same(want, blk(i), "block " .. i)
      local x, y = shovel.block(i)
      assert.are.same({ hq.ENCLOSURE[i][1] * 128, hq.ENCLOSURE[i][2] * 128 }, { x, y })
      assert.are.same({ row[1] * 64, row[3] * 64 }, { x, y })
      for _, c in ipairs(want) do
        all[#all + 1] = c
      end
    end
    table.sort(all)
    assert.are.equal(32, #all)
    assert.are.same(all, hq.enclosure_cells())
    assert.are.equal(8, shovel.BLOCK_COUNT)
  end)

  it("surrounds the HQ box and never contains one of its cells", function()
    local hq_cells = {}
    for y = 48, 51 do
      for x = 24, 27 do
        hq_cells[H.idx(x, y)] = true
      end
    end
    for _, c in ipairs(hq.enclosure_cells()) do
      assert.is_nil(hq_cells[c])
    end
    local w = stage()
    assert.are.same({ 1536, 3072 }, { w.hq.x, w.hq.y })
  end)

  it("holds brick in every level file of levels/", function()
    local files = fs.list_files("levels", "^levels/%d%d%.lua$")
    assert.is_true(#files >= 2)
    for _, path in ipairs(files) do
      local id = tonumber(path:match("^levels/(%d%d)%.lua$"))
      local built = assert(level.load_stage(id, levels.read_stage))
      for _, c in ipairs(hq.enclosure_cells()) do
        assert.are.equal(BRICK, built.cells[c], path .. " cell " .. c)
      end
    end
  end)

  it("keeps both players' spawn boxes off every block (validator rule)", function()
    for _, id in ipairs({ 1, 2 }) do
      local w = stage({ stage = id, players = 2 })
      for slot = 1, 2 do
        local t = S.player(w, slot)
        for i = 1, 8 do
          local x, y = shovel.block(i)
          assert.is_false(
            t.x < x + 128 and x < t.x + 256 and t.y < y + 128 and y < t.y + 256,
            ("stage %d slot %d overlaps block %d"):format(id, slot, i)
          )
        end
      end
    end
  end)
end)

describe("occupied (the integer box test)", function()
  it("counts present tanks of either faction; touching does not count", function()
    local w = stage()
    local e = S.enemy(w, "basic", 1152, 3072, { hold = true }) -- touches block 5 at x = 1408
    assert.is_false(shovel.occupied(w, 5))
    e.x = 1153
    assert.is_true(shovel.occupied(w, 5))
    e.present = false -- a dead or absent tank is not an obstacle
    assert.is_false(shovel.occupied(w, 5))
    e.present = true
    e.x, e.y = 1280, 3200 - 256 -- above block 7's top edge: touching block 7, in block 5
    assert.is_true(shovel.occupied(w, 5))
    assert.is_false(shovel.occupied(w, 7))
    e.present = false
    local p = S.player(w, 1)
    p.x, p.y = 1408, 2944 - 256 -- touching block 1 from above
    assert.is_false(shovel.occupied(w, 1))
    p.y = 2944 - 255
    assert.is_true(shovel.occupied(w, 1))
  end)
end)

describe("fortify (G5_PLAN §5.6.3)", function()
  it("turns all eight blocks to steel in the pickup tick: events, state and timer", function()
    local w = stage({ stage = 1 })
    local p1 = S.player(w, 1)
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    assert.are.same(same8("steel"), states(w))
    assert.is_true(enclosure_is(w, STEEL))
    assert.are.equal(D - 1, w.prog.shovel.left) -- set in phase 1, decremented in 6.4
    local tc = of(events, "terrain_changed")
    assert.are.equal(8, #tc)
    for i, e in ipairs(tc) do
      assert.are.same({ "shovel", "steel" }, { e.cause, e.to })
      assert.are.same(blk(i), e.cells)
    end
    -- order: pickup, score, then the effect's own events
    assert.are.same(
      { "powerup_taken", "score", "terrain_changed" },
      { events[1].type, events[2].type, events[3].type }
    )
    assert.are.equal(500, w.prog.players[1].score)
    assert.is_true(w.hq.alive) -- a Shovel never heals or touches the HQ
  end)

  it("is total: brick, partial brick, steel and empty all end as steel", function()
    local w = stage()
    local p1 = S.player(w, 1)
    set_block(w, 1, BRICK)
    w.cells[blk(2)[1]], w.cells[blk(2)[4]] = EMPTY, EMPTY -- partial brick
    w.cells[blk(3)[1]], w.cells[blk(3)[2]] = STEEL, STEEL -- half steel already
    set_block(w, 4, STEEL) -- entirely steel
    set_block(w, 5, EMPTY)
    w.cells[blk(6)[2]] = STEEL
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    assert.is_true(enclosure_is(w, STEEL))
    -- one event per block that changed, listing only the cells that changed:
    -- block 4 was steel already, so it has none
    local tc = of(events, "terrain_changed")
    local cells = {}
    for _, e in ipairs(tc) do
      cells[#cells + 1] = e.cells
    end
    assert.are.same({
      blk(1),
      blk(2),
      { blk(3)[3], blk(3)[4] },
      blk(5),
      { blk(6)[1], blk(6)[3], blk(6)[4] },
      blk(7),
      blk(8),
    }, cells)
  end)

  it("a fortify that changes nothing emits nothing (idempotent)", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    local events = pick_up(w, p1)
    assert.are.equal(0, #of(events, "terrain_changed"))
    assert.are.same(same8("steel"), states(w))
    assert.are.equal(D - 1, w.prog.shovel.left) -- refreshed, never added
    assert.are.equal(1000, w.prog.players[1].score)
  end)

  it(
    "a block is steel from the pickup tick and a tank beside it (touching) does not defer it",
    function()
      local w = stage()
      local p1 = S.player(w, 1)
      p1.x, p1.y = 1152, 3072 -- right edge at x = 1408: touches block 5
      pick_up(w, p1)
      assert.are.equal("steel", w.prog.shovel.blocks[5])
      assert.is_true(block_is(w, 5, STEEL))
    end
  )

  it("both players' tanks of either faction defer: an enemy in a gap waits its block", function()
    local w = stage()
    local e = S.enemy(w, "basic", GAP1_X, GAP1_Y, { hold = true })
    clear_box(w, e.x, e.y)
    pick_up(w, S.player(w, 1))
    assert.are.same(
      { "wait_steel", "steel", "steel", "steel", "steel", "steel", "steel", "steel" },
      states(w)
    )
  end)
end)

describe("a tank in a gap defers only its block (G5_PLAN §5.6.2, §5.8)", function()
  local function gap_world()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    return w, p1, p2
  end

  it("block 1 waits, cells untouched; the other seven convert", function()
    local w, _, p2 = gap_world()
    local events = pick_up(w, p2)
    assert.are.same(
      { "wait_steel", "steel", "steel", "steel", "steel", "steel", "steel", "steel" },
      states(w)
    )
    assert.is_true(block_is(w, 1, EMPTY))
    local tc = of(events, "terrain_changed")
    assert.are.equal(7, #tc)
    for k, e in ipairs(tc) do
      assert.are.same(blk(k + 1), e.cells)
    end
    for i = 2, 8 do
      assert.is_true(block_is(w, i, STEEL))
    end
  end)

  it("the deferred block turns steel on the tick the tank stops overlapping it", function()
    local w, p1, p2 = gap_world()
    pick_up(w, p2)
    local left_ticks, converted
    for k = 1, 60 do
      local before = w.prog.shovel.blocks[1]
      local events = watch(w, 1, H.frame("left"))
      local free = not shovel.occupied(w, 1)
      if before == "wait_steel" and w.prog.shovel.blocks[1] == "steel" then
        converted = of(events, "terrain_changed")[1]
        left_ticks = k
        assert.is_true(free, "converted while occupied")
        break
      end
      assert.is_false(free and before == "wait_steel", "free but still waiting at tick " .. k)
    end
    assert.is_truthy(converted)
    assert.are.same({ "shovel", "steel" }, { converted.cause, converted.to })
    assert.are.same(blk(1), converted.cells) -- the four empty cells
    assert.is_true(block_is(w, 1, STEEL))
    assert.is_true(left_ticks > 10 and left_ticks < 40)
    assert.is_true(p1.x + 256 <= 1408)
  end)

  it("an enemy standing in the gap defers its block exactly like a player", function()
    local w = stage()
    local e = S.enemy(w, "power", GAP1_X, GAP1_Y, { hold = true })
    clear_box(w, e.x, e.y)
    pick_up(w, S.player(w, 1))
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    e.x = 0 -- it drives away
    watch(w, 1, nil)
    assert.are.equal("steel", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, STEEL))
  end)
end)

describe("expiry (G5_PLAN §5.6.4, boundaries §5.5.4)", function()
  it("restores all 32 cells to fresh brick in the tick left reaches 0 (D-1, D, D+1)", function()
    local w = stage({ stage = 1 })
    local p1 = S.player(w, 1)
    -- bricks destroyed before the shovel come back too (GAME_DESIGN §4.5)
    w.cells[blk(2)[1]], w.cells[blk(6)[2]] = EMPTY, EMPTY
    set_block(w, 8, EMPTY)
    powerups.place(w, "shovel", p1.x, p1.y)
    local first = watch(w, 1, nil) -- tick 1 = the pickup tick
    assert.are.equal(8, #of(first, "terrain_changed"))
    watch(w, D - 2, nil) -- through tick D-1
    assert.are.equal(1, w.prog.shovel.left)
    assert.are.same(same8("steel"), states(w))
    assert.is_true(enclosure_is(w, STEEL))
    local events = watch(w, 1, nil) -- tick D: observed D ticks (1..D), restored in 6.4
    assert.are.equal(D, w.tick)
    assert.are.equal(0, w.prog.shovel.left)
    assert.are.same(same8("idle"), states(w))
    assert.is_true(enclosure_is(w, BRICK))
    local tc = of(events, "terrain_changed")
    assert.are.equal(8, #tc)
    for i, e in ipairs(tc) do
      assert.are.same({ "shovel_end", "brick" }, { e.cause, e.to })
      assert.are.same(blk(i), e.cells) -- steel -> brick changes every cell
    end
    local expired = of(events, "effect_expired")
    assert.are.equal(1, #expired)
    assert.are.equal("shovel", expired[1].effect)
    local last_terrain, expired_at
    for i, e in ipairs(events) do
      last_terrain = e.type == "terrain_changed" and i or last_terrain
      expired_at = e.type == "effect_expired" and i or expired_at
    end
    assert.is_true(last_terrain < expired_at) -- block events, then effect_expired
    local after = watch(w, 5, nil) -- D+1 ...: nothing more
    assert.are.equal(0, #of(after, "terrain_changed") + #of(after, "effect_expired"))
  end)

  it(
    "a free block after an expiry is brick, not steel: a destroyed brick is fresh again",
    function()
      local w = stage()
      local p1 = S.player(w, 1)
      set_block(w, 3, EMPTY)
      pick_up(w, p1)
      watch(w, D - 1, nil)
      assert.is_true(block_is(w, 3, BRICK))
      assert.are.equal(32, H.count(w, "brick"))
    end
  )

  it("expiry with wait_steel and a tank still in the gap: wait_brick, never steel", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2)
    local events = watch(w, D - 1, nil)
    assert.are.same(
      { "wait_brick", "idle", "idle", "idle", "idle", "idle", "idle", "idle" },
      states(w)
    )
    assert.is_true(block_is(w, 1, EMPTY)) -- untouched while occupied
    for i = 2, 8 do
      assert.is_true(block_is(w, i, BRICK))
    end
    assert.are.equal(1, #shovel_expiries(events))
    assert.are.equal(7, #of(events, "terrain_changed"))
    for _, e in ipairs(of(events, "terrain_changed")) do
      assert.are.equal("shovel_end", e.cause)
    end
    -- the tank leaves: the retry restores fresh brick; no steel ever follows
    local later = watch_until(w, function(x)
      return x.prog.shovel.blocks[1] == "idle"
    end, 60, H.frame("left"))
    local tc = of(later, "terrain_changed")
    assert.are.equal(1, #tc)
    assert.are.same({ "shovel_end", "brick" }, { tc[1].cause, tc[1].to })
    assert.are.same(blk(1), tc[1].cells)
    assert.is_true(enclosure_is(w, BRICK))
    assert.are.equal(0, #of(watch(w, 300, nil), "terrain_changed"))
  end)

  it("expiry with wait_steel and the block free at that tick: fresh brick, never steel", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2)
    watch(w, D - 2, nil) -- through tick D-1: block 1 still waits for steel
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    p1.x, p1.y = 1024, 3072 -- the tank leaves before the expiry tick (test construction)
    local events = watch(w, 1, nil) -- tick D: expiry in 6.4 takes the pending block
    assert.are.same(same8("idle"), states(w))
    assert.is_true(enclosure_is(w, BRICK))
    local tc = of(events, "terrain_changed")
    assert.are.equal(8, #tc)
    for _, e in ipairs(tc) do
      assert.are.equal("shovel_end", e.cause)
    end
    assert.are.same(blk(1), tc[1].cells)
  end)

  it("a retry never runs on a block the expiry already took", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2)
    watch(w, D - 1, nil)
    local sh = w.prog.shovel
    assert.are.equal("wait_brick", sh.blocks[1])
    assert.are.equal(0, sh.left)
    -- run on: the waiting block keeps waiting (no steel) while the tank stays
    local more = watch(w, 100, nil)
    assert.are.equal("wait_brick", sh.blocks[1])
    assert.are.equal(0, #of(more, "terrain_changed"))
  end)
end)

describe("repeated pickups (G5_PLAN §5.5.2, §5.6.3, §5.8)", function()
  it("refresh over a parked tank: wait_steel stays wait_steel and keeps retrying", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2)
    watch(w, 100, nil)
    assert.are.equal(D - 101, w.prog.shovel.left)
    local events = pick_up(w, p2)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    assert.are.equal(D - 1, w.prog.shovel.left) -- refreshed, not added
    assert.are.equal(0, #of(events, "terrain_changed")) -- the seven were already steel
    assert.is_true(block_is(w, 1, EMPTY))
    watch_until(w, function(x)
      return x.prog.shovel.blocks[1] == "steel"
    end, 60, H.frame("left"))
    assert.is_true(enclosure_is(w, STEEL))
  end)

  it(
    "refresh over wait_brick: the pending restore is overwritten (wait_steel, then steel)",
    function()
      local w = stage({ players = 2 })
      local p1, p2 = S.player(w, 1), S.player(w, 2)
      park(w, p1, GAP1_X, GAP1_Y)
      pick_up(w, p2)
      watch(w, D - 1, nil) -- expiry: block 1 occupied -> wait_brick
      assert.are.equal("wait_brick", w.prog.shovel.blocks[1])
      local events = pick_up(w, p2)
      assert.are.same(
        { "wait_steel", "steel", "steel", "steel", "steel", "steel", "steel", "steel" },
        states(w)
      )
      local tc = of(events, "terrain_changed")
      assert.are.equal(7, #tc) -- the seven fresh bricks became steel again
      assert.is_true(block_is(w, 1, EMPTY))
      -- the old restore never fires: the tank stays 200 ticks, then leaves
      local stay = watch(w, 200, nil)
      assert.are.equal(0, #of(stay, "terrain_changed"))
      assert.is_true(block_is(w, 1, EMPTY))
      local left = watch_until(w, function(x)
        return x.prog.shovel.blocks[1] == "steel"
      end, 60, H.frame("left"))
      local c = of(left, "terrain_changed")
      assert.are.equal(1, #c)
      assert.are.same({ "shovel", "steel" }, { c[1].cause, c[1].to })
      -- and the second run ends with a full restore
      local rest = watch(w, D, nil)
      assert.are.same(same8("idle"), states(w))
      assert.is_true(enclosure_is(w, BRICK))
      for _, e in ipairs(of(rest, "terrain_changed")) do
        assert.are.equal("shovel_end", e.cause)
      end
    end
  )

  it("refresh over wait_brick caused by an enemy parked in the gap", function()
    local w = stage()
    local e = S.enemy(w, "basic", GAP1_X, GAP1_Y, { hold = true })
    clear_box(w, e.x, e.y)
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    watch(w, D - 1, nil)
    assert.are.equal("wait_brick", w.prog.shovel.blocks[1])
    pick_up(w, p1)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
  end)

  it("refresh repairs a steel block shot open by a star-3 player, then restore", function()
    local w = stage()
    local p1 = S.player(w, 1)
    p1.level = 3
    p1.facing = "right"
    pick_up(w, p1)
    assert.is_true(enclosure_is(w, STEEL))
    -- p1 at x = 1024 fires right: the steel strip opens (power bullet)
    local opened = {}
    local events = watch(w, 30, function(tick)
      return tick == 2 and fire() or nil
    end)
    for _, e in ipairs(of(events, "terrain_destroyed")) do
      assert.are.equal("steel", e.terrain)
      for _, c in ipairs(e.cells) do
        opened[#opened + 1] = c
      end
    end
    assert.is_true(#opened > 0)
    table.sort(opened)
    local blocks_now = states(w)
    assert.are.same(same8("steel"), blocks_now) -- a shot-open block stays steel
    assert.are.equal(#opened, 32 - H.count(w, "steel"))
    -- the next pickup repairs exactly the opened cells, one event per block
    local fix = pick_up(w, p1)
    assert.is_true(enclosure_is(w, STEEL))
    local listed = {}
    for _, e in ipairs(of(fix, "terrain_changed")) do
      assert.are.same({ "shovel", "steel" }, { e.cause, e.to })
      for _, c in ipairs(e.cells) do
        listed[#listed + 1] = c
      end
    end
    table.sort(listed)
    assert.are.same(opened, listed)
    -- the restore at the end still returns the whole enclosure to brick
    watch(w, D, nil)
    assert.is_true(enclosure_is(w, BRICK))
  end)

  it("a shot-open block with a tank standing in its gap becomes wait_steel", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    pick_up(w, p2)
    park(w, p1, GAP1_X, GAP1_Y) -- the steel was shot open and a tank drove into the gap
    pick_up(w, p2)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, EMPTY))
  end)

  it("two pickups in consecutive ticks: refreshed once to the full value", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    local ev = pick_up(w, p1)
    assert.are.equal(2, w.tick)
    assert.are.equal(D - 1, w.prog.shovel.left)
    assert.are.equal(1, #of(ev, "powerup_taken"))
    assert.are.equal(0, #of(ev, "terrain_changed"))
    watch(w, D - 2, nil) -- tick D: the first run's end has passed with no expiry
    assert.are.equal(1, w.prog.shovel.left)
    assert.are.same(same8("steel"), states(w))
    local end_ev = watch(w, 1, nil) -- tick D+1 = 2 + D - 1: the refreshed run ends
    assert.are.equal(D + 1, w.tick)
    assert.are.equal(1, #shovel_expiries(end_ev))
    assert.is_true(enclosure_is(w, BRICK))
  end)

  it("a pickup in the very tick the run would expire cancels that expiry", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    watch(w, D - 2, nil)
    assert.are.equal(D - 1, w.tick)
    local ev = pick_up(w, p1) -- tick D: phase 1 refreshes before the decrement
    assert.are.equal(D, w.tick)
    assert.are.equal(0, #shovel_expiries(ev))
    assert.are.equal(0, #of(ev, "terrain_changed"))
    assert.are.same(same8("steel"), states(w))
    assert.are.equal(D - 1, w.prog.shovel.left)
    local end_ev = watch(w, D - 1, nil)
    assert.are.equal(2 * D - 1, w.tick)
    assert.are.equal(1, #shovel_expiries(end_ev))
    assert.are.same(same8("idle"), states(w))
  end)

  it("expiry in 6.4 of T, then a pickup in phase 1 of T+1: a fresh run, nothing stale", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2)
    watch(w, D - 1, nil) -- tick D: expiry; block 1 occupied -> wait_brick
    assert.are.equal("wait_brick", w.prog.shovel.blocks[1])
    local ev = pick_up(w, p2) -- tick D+1
    assert.are.equal(D + 1, w.tick)
    assert.are.equal(0, #shovel_expiries(ev))
    assert.are.same(
      { "wait_steel", "steel", "steel", "steel", "steel", "steel", "steel", "steel" },
      states(w)
    )
    assert.are.equal(D - 1, w.prog.shovel.left)
    local end_ev = watch(w, D - 1, H.frame("left")) -- the tank leaves, then the second run ends
    assert.are.equal(1, #shovel_expiries(end_ev))
    assert.are.same(same8("idle"), states(w))
    assert.is_true(enclosure_is(w, BRICK))
  end)

  it("an expiry then an idle pickup restores and re-fortifies all eight", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    watch(w, D - 1, nil)
    assert.are.same(same8("idle"), states(w))
    local ev = pick_up(w, p1)
    assert.are.same(same8("steel"), states(w))
    assert.are.equal(8, #of(ev, "terrain_changed"))
    assert.is_true(enclosure_is(w, STEEL))
  end)
end)

describe("the §5.6.2 table, row by row (direct, every state and occupancy)", function()
  -- Builds a world whose block 1 is in `state` with `left`, optionally with
  -- an enemy standing on it (cells emptied under the tank).
  local function setup(state, left, occupied)
    local w = stage()
    local sh = w.prog.shovel
    for i = 1, 8 do
      sh.blocks[i] = "idle"
    end
    sh.left = left
    sh.blocks[1] = state
    set_block(w, 1, (state == "steel" or state == "wait_brick") and STEEL or BRICK)
    if occupied then
      local e = S.enemy(w, "basic", GAP1_X, GAP1_Y, { hold = true })
      clear_box(w, e.x, e.y)
    end
    return w
  end

  local function events_of(w, fn)
    fn(w, world.emit)
    return w.events:drain()
  end

  for _, from in ipairs({ "idle", "steel", "wait_steel", "wait_brick" }) do
    it(
      "fortify from " .. from .. ": free -> steel, occupied -> wait_steel (cells untouched)",
      function()
        local w = setup(from, from == "idle" and 0 or 500, false)
        events_of(w, shovel.fortify)
        assert.are.equal("steel", w.prog.shovel.blocks[1])
        assert.is_true(block_is(w, 1, STEEL))
        assert.are.equal(D, w.prog.shovel.left)
        w = setup(from, from == "idle" and 0 or 500, true)
        events_of(w, shovel.fortify)
        assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
        assert.is_true(block_is(w, 1, EMPTY))
      end
    )
  end

  for _, from in ipairs({ "steel", "wait_steel" }) do
    it("expiry from " .. from .. ": free -> idle (fresh brick), occupied -> wait_brick", function()
      local w = setup(from, 1, false)
      local ev = events_of(w, shovel.upkeep)
      assert.are.equal("idle", w.prog.shovel.blocks[1])
      assert.is_true(block_is(w, 1, BRICK))
      assert.are.equal(1, #shovel_expiries(ev))
      w = setup(from, 1, true)
      events_of(w, shovel.upkeep)
      assert.are.equal("wait_brick", w.prog.shovel.blocks[1])
      assert.is_true(block_is(w, 1, EMPTY))
    end)
  end

  it("expiry from idle changes nothing (no block was running)", function()
    local w = setup("idle", 1, false)
    events_of(w, shovel.upkeep)
    assert.are.equal("idle", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, BRICK))
  end)

  it("retry wait_brick: free -> idle (fresh brick), occupied -> stays", function()
    local w = setup("wait_brick", 0, false)
    local ev = events_of(w, shovel.upkeep)
    assert.are.equal("idle", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, BRICK))
    assert.are.equal(0, #shovel_expiries(ev)) -- left was already 0
    w = setup("wait_brick", 0, true)
    events_of(w, shovel.upkeep)
    assert.are.equal("wait_brick", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, EMPTY))
  end)

  it("retry wait_steel needs a free block and left > 0", function()
    local w = setup("wait_steel", 5, false)
    local ev = events_of(w, shovel.upkeep)
    assert.are.equal("steel", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, STEEL))
    assert.are.equal(1, #of(ev, "terrain_changed"))
    w = setup("wait_steel", 5, true)
    events_of(w, shovel.upkeep)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    -- a wait_steel retry never runs once the shovel is over (the state cannot
    -- arise in play, the expiry takes every pending block; asserted directly)
    w = setup("wait_steel", 0, false)
    events_of(w, shovel.upkeep)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, BRICK))
    -- and the expiry takes the block before any retry could
    w = setup("wait_steel", 1, false)
    events_of(w, shovel.upkeep)
    assert.are.equal("idle", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, BRICK))
  end)

  it("a steel block with its cells untouched stays steel with no event while running", function()
    local w = setup("steel", 50, false)
    local ev = events_of(w, shovel.upkeep)
    assert.are.equal("steel", w.prog.shovel.blocks[1])
    assert.are.equal(0, #ev)
    assert.are.equal(49, w.prog.shovel.left)
  end)
end)

describe("the warning (G5_PLAN §5.6.9)", function()
  it("is emitted once when left becomes 180 and the run ends at D", function()
    local w = stage()
    local p1 = S.player(w, 1)
    local events = pick_up(w, p1)
    for _, e in ipairs(watch(w, D + 20, nil)) do
      events[#events + 1] = e
    end
    local warns = of(events, "shovel_warning")
    assert.are.equal(1, #warns)
    assert.are.same({ WARN, 1 + (D - 1 - WARN) }, { warns[1].left, warns[1].tick })
    assert.are.equal(1, #shovel_expiries(events))
    assert.are.equal(D, shovel_expiries(events)[1].tick)
    assert.are.equal(0, w.prog.shovel.left)
  end)

  it("a refresh above 180 re-arms it; a refresh below 180 re-arms it too", function()
    local w = stage()
    local p1 = S.player(w, 1)
    local pickups = { [1] = true, [500] = true, [1600] = true }
    local warned, expired = {}, {}
    for tick = 1, 2820 do
      if pickups[tick] then
        powerups.place(w, "shovel", p1.x, p1.y)
      end
      local ev = watch(w, 1, nil)
      for _, e in ipairs(of(ev, "shovel_warning")) do
        warned[#warned + 1] = e.tick
      end
      for _, e in ipairs(shovel_expiries(ev)) do
        expired[#expired + 1] = e.tick
      end
    end
    -- run 1 refreshed at 500 (left 701 > 180: its warning at 1020 never comes);
    -- run 2 warns at 500 + 1199 - 180 = 1519, refreshed at 1600 (left 99 < 180)
    -- -> warns again at 1600 + 1199 - 180 = 2619, expires at 1600 + 1199 = 2799
    assert.are.same({ 1519, 2619 }, warned)
    assert.are.same({ 2799 }, expired)
  end)

  it("tuning with the warning as long as the run still warns once", function()
    local w = stage({ tuning = { shovel_ticks = 100, shovel_warning_ticks = 100 } })
    local events = pick_up(w, S.player(w, 1))
    for _, e in ipairs(watch(w, 110, nil)) do
      events[#events + 1] = e
    end
    local warns = of(events, "shovel_warning")
    assert.are.same({ 1, 99 }, { #warns, warns[1].left }) -- in the first tick, left = 99
    local off = stage({ tuning = { shovel_ticks = 100, shovel_warning_ticks = 0 } })
    local quiet = pick_up(off, S.player(off, 1))
    for _, e in ipairs(watch(off, 110, nil)) do
      quiet[#quiet + 1] = e
    end
    assert.are.equal(0, #of(quiet, "shovel_warning"))
  end)
end)

describe("bullets around a conversion (G5_PLAN §5.6.6)", function()
  local function hq_events(events)
    return #of(events, "bullet_hit_hq") + #of(events, "hq_destroyed")
  end

  it(
    "fortify runs before the bullet phase: a bullet in the gap is consumed as a steel hit",
    function()
      local w = stage()
      local p1 = S.player(w, 1)
      set_block(w, 5, EMPTY)
      local b = S.player_bullet(w, 1, 1440, 3100, "right", 17)
      powerups.place(w, "shovel", p1.x, p1.y)
      local events = watch(w, 1, nil)
      local hits = of(events, "bullet_hit_solid")
      assert.are.equal(1, #hits)
      assert.are.same(
        { b.id, "steel", false },
        { hits[1].bullet, hits[1].terrain, hits[1].at_spawn }
      )
      assert.are.equal(0, #w.bullets)
      assert.are.equal(0, #of(events, "terrain_destroyed")) -- a level-0 bullet does not break steel
      assert.is_true(block_is(w, 5, STEEL))
      assert.are.equal(0, hq_events(events))
      assert.is_true(w.hq.alive)
    end
  )

  it("control: the same bullet without the pickup flies through the gap and hits the HQ", function()
    local w = stage()
    set_block(w, 5, EMPTY)
    S.player_bullet(w, 1, 1440, 3100, "right", 17)
    local events = S.run(w, 6, nil)
    assert.are.equal(1, #of(events, "bullet_hit_hq"))
    assert.is_false(w.hq.alive)
  end)

  it("an enemy bullet follows the same rule", function()
    local w = stage()
    local p1 = S.player(w, 1)
    local shooter = S.enemy(w, "basic", 2560, 1024, { hold = true })
    set_block(w, 5, EMPTY)
    H.add_bullet(w, shooter.id, 1440, 3100, "right", 17)
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    local hits = of(events, "bullet_hit_solid")
    assert.are.equal(1, #hits)
    assert.are.equal("steel", hits[1].terrain)
    assert.are.equal(0, #w.bullets)
    assert.are.equal(0, #of(events, "terrain_destroyed")) -- enemy bullets never open steel
    assert.is_true(w.hq.alive)
  end)

  it("a star-3 bullet in the gap opens the new steel (a normal steel hit)", function()
    local w = stage()
    local p1 = S.player(w, 1)
    set_block(w, 5, EMPTY)
    local b = S.player_bullet(w, 1, 1440, 3100, "right", 17)
    b.power = true
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    assert.are.equal("steel", of(events, "bullet_hit_solid")[1].terrain)
    local destroyed = of(events, "terrain_destroyed")
    assert.is_true(#destroyed >= 1)
    for _, e in ipairs(destroyed) do
      assert.are.equal("steel", e.terrain)
    end
    assert.are.equal("steel", w.prog.shovel.blocks[5]) -- the block stays steel, shot open
  end)

  it("a bullet whose new box has left the block flies on: not consumed, not lost", function()
    local w = stage()
    local p1 = S.player(w, 1)
    set_block(w, 1, EMPTY)
    local b = S.player_bullet(w, 1, 1440, 2929, "up", 17) -- 2929 -> 2912: leaves block 1
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    assert.are.equal(0, #of(events, "bullet_hit_solid"))
    assert.are.same({ true, 2912 }, { b.alive, b.y })
    local rest = watch(w, 200, nil) -- it ends at the field edge: exactly one end event
    local ends = of(rest, "bullet_hit_solid")
    assert.are.equal(1, #ends)
    assert.are.same({ b.id, "bound" }, { ends[1].bullet, ends[1].kind })
    assert.are.equal(0, #w.bullets)
  end)

  it("the muzzle is tested against the cells after phase 1", function()
    local w = stage()
    local p1 = S.player(w, 1)
    set_block(w, 5, EMPTY)
    p1.x, p1.y, p1.facing = 1152, 3072, "right" -- right edge touches block 5
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, fire())
    local hits = of(events, "bullet_hit_solid")
    assert.are.equal(1, #hits)
    assert.are.same({ "steel", true }, { hits[1].terrain, hits[1].at_spawn })
    assert.are.equal(0, #w.bullets)
    assert.is_true(w.hq.alive)
  end)

  it("restore runs after the bullet phase: a bullet in a shot-open gap is hit next tick", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    watch(w, D - 2, nil) -- through tick D-1
    set_block(w, 5, EMPTY) -- a star-3 breach of the steel block (test construction)
    local b = S.player_bullet(w, 1, 1425, 3100, "right", 17)
    local events = watch(w, 1, nil) -- tick D: the gap is open in the bullet phase
    assert.are.equal(D, w.tick)
    assert.are.equal(0, #of(events, "bullet_hit_solid"))
    assert.are.same({ true, 1442 }, { b.alive, b.x })
    assert.is_true(block_is(w, 5, BRICK)) -- ... and restored in 6.4, around the bullet
    local ends = watch(w, 1, nil) -- tick D+1: the ordinary test at the new box
    local hits = of(ends, "bullet_hit_solid")
    assert.are.equal(1, #hits)
    assert.are.same({ b.id, "brick" }, { hits[1].bullet, hits[1].terrain })
    assert.is_true(#of(ends, "terrain_destroyed") >= 1)
    assert.are.equal(0, #w.bullets)
    assert.is_true(w.hq.alive)
    assert.are.equal(0, hq_events(ends))
  end)

  it("the steel enclosure shields the HQ exactly as brick does", function()
    local w = stage()
    local p1 = S.player(w, 1)
    pick_up(w, p1)
    local b = S.player_bullet(w, 1, 1300, 3180, "right", 34)
    local events = watch(w, 12, nil)
    assert.is_false(b.alive)
    assert.are.equal(0, hq_events(events))
    assert.is_true(w.hq.alive)
    assert.are.equal("steel", of(events, "bullet_hit_solid")[1].terrain)
  end)
end)

describe("no stale operation (G5_PLAN §5.6.5)", function()
  it("a long chain of parked tank, expiries and refreshes ends fully idle and quiet", function()
    local w = stage({ players = 2 })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    park(w, p1, GAP1_X, GAP1_Y)
    pick_up(w, p2) -- wait_steel for block 1
    watch(w, D - 1, nil) -- expiry: wait_brick
    pick_up(w, p2) -- overwrite: wait_steel
    pick_up(w, p2) -- idempotent
    watch(w, 150, nil)
    assert.are.equal("wait_steel", w.prog.shovel.blocks[1])
    assert.is_true(block_is(w, 1, EMPTY))
    watch_until(w, function(x)
      return x.prog.shovel.blocks[1] == "steel"
    end, 60, H.frame("left"))
    watch(w, D, nil)
    assert.are.same(same8("idle"), states(w))
    assert.are.equal(0, w.prog.shovel.left)
    assert.is_true(enclosure_is(w, BRICK))
    assert.are.equal(0, #of(watch(w, 400, nil), "terrain_changed"))
    assert.are.same(same8("idle"), states(w))
  end)

  it("the whole sequence is deterministic: two runs hash identically every tick", function()
    local function run()
      local w = stage({ players = 2, seed = 5 })
      local p1, p2 = S.player(w, 1), S.player(w, 2)
      park(w, p1, GAP1_X, GAP1_Y)
      local hashes = {}
      for tick = 1, 1500 do
        if tick == 1 or tick == 700 or tick == 1300 then
          powerups.place(w, "shovel", p2.x, p2.y)
        end
        S.run(w, 1, tick > 300 and H.frame("left") or nil)
        hashes[#hashes + 1] = sim.hash(w)
      end
      return hashes
    end
    local a, b = run(), run()
    assert.are.same(a, b)
    assert.is_true(a[1] ~= a[2]) -- the hash moves
  end)
end)

describe("terrain invariant 9, amended (G5_PLAN §5.6.9)", function()
  local function fixture()
    local w = stage()
    local prev = world.copy_cells(w.cells)
    return w, prev, hq.enclosure_cells()[1]
  end

  local function event(cells, cause, to)
    return {
      type = "terrain_changed",
      cause = cause or "shovel",
      to = to or "steel",
      cells = cells,
    }
  end

  it("accepts an announced enclosure change to steel or brick", function()
    local w, prev, c = fixture()
    w.cells[c] = STEEL -- brick -> steel (fortify)
    assert.are.same({}, world.terrain_violations(prev, w.cells, { event({ c }) }))
    prev = world.copy_cells(w.cells)
    w.cells[c] = BRICK -- steel -> brick (restore)
    assert.are.same(
      {},
      world.terrain_violations(prev, w.cells, { event({ c }, "shovel_end", "brick") })
    )
    prev = world.copy_cells(w.cells)
    w.cells[c] = EMPTY -- shot away: a destruction, no event needed
    assert.are.same({}, world.terrain_violations(prev, w.cells, {}))
    prev = world.copy_cells(w.cells)
    w.cells[c] = BRICK -- a destroyed brick restored fresh
    assert.are.same(
      {},
      world.terrain_violations(prev, w.cells, { event({ c }, "shovel_end", "brick") })
    )
    prev = world.copy_cells(w.cells)
    w.cells[c] = EMPTY -- ... and steel shot away and restored in one tick (net: steel -> brick)
    w.cells[c] = BRICK
    assert.are.same({}, world.terrain_violations(prev, w.cells, {}))
  end)

  it(
    "rejects an enclosure change with no event, and with events that do not list the cell",
    function()
      local w, prev, c = fixture()
      w.cells[c] = STEEL
      local v = world.terrain_violations(prev, w.cells, {})
      assert.are.equal(1, #v)
      assert.matches("cell " .. c .. " changed from brick to steel", v[1], 1, true)
      assert.are.equal(1, #world.terrain_violations(prev, w.cells, nil)) -- the G2 text
      assert.are.equal(1, #world.terrain_violations(prev, w.cells))
      assert.are.equal(1, #world.terrain_violations(prev, w.cells, { event({ c + 1 }) }))
      -- an event of another type does not announce anything
      local fake = { type = "terrain_destroyed", terrain = "brick", cells = { c } }
      assert.are.equal(1, #world.terrain_violations(prev, w.cells, { fake }))
    end
  )

  it("rejects a change outside the enclosure even when an event lists it", function()
    local w = stage()
    local prev = world.copy_cells(w.cells)
    local outside = H.idx(0, 0)
    w.cells[outside] = STEEL -- empty -> steel somewhere else
    assert.are.equal(1, #world.terrain_violations(prev, w.cells, { event({ outside }) }))
    -- a cell next to the enclosure is outside too
    local prev2 = world.copy_cells(w.cells)
    local next_to = H.idx(21, 46)
    w.cells[next_to] = BRICK
    assert.are.equal(1, #world.terrain_violations(prev2, w.cells, { event({ next_to }) }))
  end)

  it("rejects a wrong target even inside the enclosure, announced or not", function()
    for _, name in ipairs({ "water", "forest", "ice", "block" }) do
      local w, prev, c = fixture()
      w.cells[c] = terrain.CODE[name]
      assert.are.equal(1, #world.terrain_violations(prev, w.cells, { event({ c }) }), name)
    end
    -- destructive changes stay legal everywhere, with or without events
    local w, prev, c = fixture()
    w.cells[c] = EMPTY
    assert.are.same({}, world.terrain_violations(prev, w.cells, nil))
    assert.are.same({}, world.terrain_violations(prev, w.cells, {}))
  end)

  it("a forged change in a running scenario is reported by the runner", function()
    local real = sim.step
    local function forge(cell, listed)
      local w = stage()
      sim.step = function(world_, frame)
        real(world_, frame)
        world_.cells[cell] = STEEL
        if listed then
          world.emit(
            world_,
            { type = "terrain_changed", cause = "shovel", to = "steel", cells = { cell } }
          )
        end
      end
      local ok, err = pcall(S.run, w, 1, nil)
      sim.step = real
      return ok, tostring(err)
    end
    local inside = hq.enclosure_cells()[1]
    local ok, err = forge(inside, false) -- unannounced
    assert.is_false(ok)
    assert.matches("terrain: cell " .. inside, err, 1, true)
    ok, err = forge(H.idx(0, 0), true) -- announced, but not an enclosure cell
    assert.is_false(ok)
    assert.matches("terrain: cell " .. H.idx(0, 0), err, 1, true)
    ok = forge(inside, true) -- announced inside the enclosure: legal
    assert.is_true(ok)
  end)

  it("arena worlds keep the G2 text: no event, no conversion", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 0, 24 }, { 24, 24 })) })
    local prev = world.copy_cells(w.cells)
    local c = hq.enclosure_cells()[1]
    w.cells[c] = STEEL -- empty -> steel, with no event
    assert.are.equal(1, #world.terrain_violations(prev, w.cells, {}))
    assert.are.equal(1, #world.terrain_violations(prev, w.cells))
  end)

  it("the shovel state invariants are asserted (left > 0, block states, steel cells)", function()
    local w = stage()
    local function has(text)
      for _, v in ipairs(sim.violations(w)) do
        if v:find(text, 1, true) then
          return true
        end
      end
      return false
    end
    w.prog.shovel.blocks[3] = "steel"
    assert.is_true(has("shovel block 3 is steel with left = 0"))
    w.prog.shovel.left = 5
    for i = 1, 8 do
      w.prog.shovel.blocks[i] = i == 3 and "wait_steel" or "steel"
    end
    for i = 1, 8 do
      set_block(w, i, STEEL)
    end
    assert.is_false(has("shovel"))
    w.cells[blk(2)[1]] = BRICK -- a steel block holding brick
    assert.is_true(has("shovel block 2 is steel but cell"))
    w.cells[blk(2)[1]] = EMPTY -- shot open is fine
    assert.is_false(has("shovel block 2"))
    w.prog.shovel.blocks[4] = "wait_brick"
    assert.is_true(has("shovel block 4 is wait_brick with left = 5"))
  end)
end)

describe("the Shovel power-up end to end (G5_PLAN §5.5.3)", function()
  it(
    "a player drives onto it: 500 points, the enclosure steel, then brick after D ticks",
    function()
      local w = stage({ stage = 1 })
      local p1 = S.player(w, 1)
      local u = powerups.place(w, "shovel", 1024, 2816) -- two half-tiles above player 1
      assert.are.same({ 1024, 3072 }, { p1.x, p1.y })
      local events, n = watch_until(w, function(x)
        return x.prog.powerup == nil
      end, 40, H.frame("up"))
      assert.is_true(n >= 2) -- the 1-tick pickup latency
      local taken = of(events, "powerup_taken")
      assert.are.equal(1, #taken)
      assert.are.same({ u.id, "shovel", 1 }, { taken[1].id, taken[1].kind, taken[1].slot })
      local score = of(events, "score")
      assert.are.same({ 500, "powerup" }, { score[1].points, score[1].reason })
      assert.are.equal(500, w.prog.players[1].score)
      local tc = of(events, "terrain_changed")
      assert.are.equal(8, #tc)
      assert.is_true(enclosure_is(w, STEEL))
      assert.are.same(same8("steel"), states(w))
      local picked_tick = taken[1].tick
      watch(w, D - 1, nil)
      assert.are.equal(picked_tick + D - 1, w.tick)
      assert.are.same(same8("idle"), states(w))
      assert.is_true(enclosure_is(w, BRICK))
      assert.is_true(w.hq.alive)
    end
  )

  it("works on stage 02 and with two players (the lower slot collects)", function()
    local w = stage({ stage = 2, players = 2 })
    local p1 = S.player(w, 1)
    powerups.place(w, "shovel", p1.x, p1.y)
    local events = watch(w, 1, nil)
    assert.are.equal(1, #of(events, "powerup_taken"))
    assert.are.same(same8("steel"), states(w))
    assert.is_true(enclosure_is(w, STEEL))
  end)
end)

describe("a fuzz of tanks, bullets and pickups around the enclosure", function()
  local DIRS = { "up", "down", "left", "right" }

  -- Runs worlds (a new one whenever the stage ends) until `ticks` ticks
  -- were played in total.
  local function drive(seed, ticks)
    local r = rng_mod.new(seed * 7919 + 13)
    local seen = { wait_steel = 0, wait_brick = 0, steel = 0 }
    local hashes, total, runs = {}, 0, 0
    while total < ticks do
      runs = runs + 1
      local w = S.world({ stage = 1, rules = 2, players = 2, seed = seed * 100 + runs })
      local cur, hold = {}, {}
      while total < ticks and not w.outcome do
        local frame = { {}, {} }
        for slot = 1, 2 do
          local t = S.player(w, slot)
          if (hold[slot] or 0) <= 0 then
            local k = r:range(1, 9)
            if k <= 4 then
              cur[slot] = DIRS[k]
            elseif k <= 7 and t then -- toward the HQ
              local dx, dy = 1664 - (t.x + 128), 3200 - (t.y + 128)
              if math.abs(dx) > math.abs(dy) then
                cur[slot] = dx > 0 and "right" or "left"
              else
                cur[slot] = dy > 0 and "down" or "up"
              end
            else
              cur[slot] = nil
            end
            hold[slot] = r:range(5, 30)
          end
          hold[slot] = hold[slot] - 1
          local press = r:range(1, 5) == 1
          frame[slot] = { dir = cur[slot], fire = press, fire_pressed = press }
        end
        if w.tick % 40 == 7 then -- bricks shot away (test construction: a destruction)
          set_block(w, r:range(1, 8), EMPTY)
        end
        if w.tick % 170 == 25 then
          for slot = 1, 2 do
            local t = S.player(w, slot)
            if t and t.present then
              powerups.place(w, "shovel", t.x, t.y)
              break
            end
          end
        end
        watch(w, 1, frame)
        total = total + 1
        for _, st in ipairs(w.prog.shovel.blocks) do
          seen[st] = (seen[st] or 0) + 1
        end
        hashes[#hashes + 1] = sim.hash(w)
      end
    end
    return seen, hashes, runs
  end

  it("keeps every invariant, only legal transitions, and never traps a tank (2 seeds)", function()
    local waited = 0
    for _, seed in ipairs({ 3, 11 }) do
      local seen = drive(seed, 4000)
      assert.is_true(seen.steel > 0)
      waited = waited + seen.wait_steel + seen.wait_brick
    end
    assert.is_true(waited > 0, "no tank ever deferred a block in the fuzz")
  end)

  it("is deterministic", function()
    local _, a = drive(3, 800)
    local _, b = drive(3, 800)
    assert.are.same(a, b)
  end)
end)
