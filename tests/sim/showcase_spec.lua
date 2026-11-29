-- G3 showcase arena (G3 plan §8.4, §18.14): the level validates and holds
-- every Classic terrain type, the X block under the HQ decor still blocks
-- tanks and bullets and never breaks (scenario test with InputFrames), and
-- the approved showcase golden exercises what it is for. Pure simulation:
-- the showcase uses existing sim features only.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local arena = require("src.sim.arena")
local terrain = require("src.sim.terrain")
local validate_levels = require("tools.validate_levels")

local ACTIVE = tuning.load()
local N = 52 -- cells per row
local T = 256 -- one tile in u
local H = 128 -- one half-tile in u

local function built()
  return level.load_arena("g3_showcase", levels.read_arena)
end

local function cell(w_or_cells, c, r)
  local cells = w_or_cells.cells or w_or_cells
  return cells[r * N + c + 1]
end

local function count(cells, kind)
  local code, n = terrain.CODE[kind], 0
  for _, v in ipairs(cells) do
    if v == code then
      n = n + 1
    end
  end
  return n
end

-- InputFrame for P1 only.
local function p1(dir, press)
  return {
    { dir = dir, fire = press == true, fire_pressed = press == true },
    { dir = nil, fire = false, fire_pressed = false },
  }
end

local function new_world(player_level)
  return sim.new({ arena = built(), tuning = ACTIVE.values, seed = 1, player_level = player_level })
end

-- Steps `n` ticks with `frame`, collecting the events and checking the
-- invariants on every tick.
local function run(w, frame, n, into)
  into = into or {}
  for _ = 1, n do
    sim.step(w, frame)
    assert.are.same({}, sim.violations(w))
    for _, e in ipairs(w.events:drain()) do
      into[#into + 1] = e
    end
  end
  return into
end

describe("g3_showcase level", function()
  it("validates with the arena profile, under its own name", function()
    assert.are.same(
      {},
      validate_levels.check_file("levels/arenas/g3_showcase.lua", "arena", "g3_showcase")
    )
    local b = built()
    assert.are.equal("g3_showcase", b.name)
    -- its own arena id, different from the other arenas'
    local id = arena.id(b)
    assert.are_not.equal(arena.id(level.load_arena("g2_terrain", levels.read_arena)), id)
    assert.are_not.equal(arena.id(arena.load("g1_arena")), id)
  end)

  it("holds every Classic terrain type, a partial brick piece and the X block", function()
    local cells = built().cells
    for _, kind in ipairs({ "brick", "steel", "water", "forest", "ice", "block" }) do
      assert.is_true(count(cells, kind) > 0, kind)
    end
    -- a partial (half-tile) brick piece: the half-tile at row 7 col 3 is
    -- brick while the rest of its 1-tile block (rows 6-7, cols 2-3) is not
    -- all brick
    local B = terrain.CODE.brick
    assert.are.equal(B, cell(cells, 6, 14))
    assert.are_not.equal(B, cell(cells, 4, 14))
    -- the 1-tile X block at the bottom centre (cols 12-13, rows 24-25 in
    -- half-tiles: cells 24-27, rows 48-51) inside a brick ring
    assert.are.equal(16, count(cells, "block"))
    for r = 48, 51 do
      for c = 24, 27 do
        assert.are.equal(terrain.CODE.block, cell(cells, c, r))
      end
      assert.are.equal(B, cell(cells, 22, r)) -- ring, left
      assert.are.equal(B, cell(cells, 29, r)) -- ring, right
    end
    for c = 22, 29 do
      assert.are.equal(B, cell(cells, c, 46)) -- ring, top
    end
  end)

  it("has P1, P2, four target dummies and one turret, placed as the skins expect", function()
    local e = built().entities
    assert.are.equal(7, #e)
    assert.are.same({ "player", 1 }, { e[1].kind, e[1].slot })
    assert.are.same({ "player", 2 }, { e[2].kind, e[2].slot })
    for i = 3, 6 do
      assert.are.same({ "target", "down" }, { e[i].kind, e[i].facing })
    end
    assert.are.same({ "turret", "left" }, { e[7].kind, e[7].facing })
  end)
end)

describe("g3_showcase X block under the HQ decor (scenario)", function()
  it("blocks P1 and its shots, normal and power, and never breaks", function()
    for _, lvl in ipairs({ 0, 3 }) do
      local w = new_world(lvl)
      local t = w.tanks[1]
      local block0 = count(w.cells, "block")
      -- P1 drives right from its spawn into the ring (contact at col 11)
      run(w, p1("right"), 60)
      assert.are.same({ 11 * H - T, 24 * H }, { t.x, t.y })
      -- one point-blank shot opens the ring's left side (brick)
      local ev = run(w, p1(nil, true), 1)
      run(w, p1(nil), 40, ev)
      local opened = false
      for _, e in ipairs(ev) do
        opened = opened or (e.type == "terrain_destroyed" and e.terrain == "brick")
      end
      assert.is_true(opened, "the ring brick broke")
      -- the tank drives on and stops in contact with the X block (col 12)
      run(w, p1("right"), 30)
      assert.are.same({ 12 * H - T, 24 * H }, { t.x, t.y })
      -- shots into the block: each hits it, nothing is destroyed
      ev = {}
      for _ = 1, 3 do
        run(w, p1(nil, true), 1, ev)
        run(w, p1(nil), 30, ev)
      end
      -- (the turret keeps firing into its own lane far above; only P1's
      -- bullets count here)
      local hits, destroyed, mine = 0, 0, {}
      for _, e in ipairs(ev) do
        if e.type == "shot" and e.tank == 1 then
          mine[e.bullet] = true
        elseif e.type == "bullet_hit_solid" and mine[e.bullet] then
          assert.are.equal("block", e.terrain)
          hits = hits + 1
        elseif e.type == "terrain_destroyed" and (mine[e.bullet] or e.terrain == "block") then
          destroyed = destroyed + 1
        end
      end
      assert.are.equal(3, hits, "level " .. lvl)
      assert.are.equal(0, destroyed, "level " .. lvl)
      assert.are.equal(block0, count(w.cells, "block"))
      -- still blocked
      run(w, p1("right"), 30)
      assert.are.equal(12 * H - T, t.x)
    end
  end)
end)

describe("g3_showcase golden replay", function()
  local r = assert(serialize.decode(assert(fs.read("tests/fixtures/replays/g3_showcase.lua"))))

  -- Replays the golden and observes it.
  local function observe()
    local o = {
      shots = {},
      hits = {},
      friendly = 0,
      destroyed = { brick = 0, steel = 0 },
      steel_events = 0,
      turret_brick = 0,
      turret_forest = {},
      slides = 0,
      blocks = {},
    }
    local owner, sliding = {}, {}
    local partial = (14 * N) + 6 + 1 -- the partial brick piece's top-left cell
    o.partial_at_start = nil
    local res = assert(replay.run(r, ACTIVE, {
      resolve_arena = levels.read_arena,
      on_tick = function(w, _, events)
        o.partial_at_start = o.partial_at_start or w.cells[partial]
        for _, e in ipairs(events) do
          if e.type == "shot" then
            owner[e.bullet] = e.tank
            o.shots[e.tank] = (o.shots[e.tank] or 0) + 1
          elseif e.type == "tank_hit" then
            o.hits[e.tank] = (o.hits[e.tank] or 0) + 1
            if e.friendly then
              o.friendly = o.friendly + 1
            end
          elseif e.type == "terrain_destroyed" then
            o.destroyed[e.terrain] = o.destroyed[e.terrain] + #e.cells
            if e.terrain == "steel" then
              o.steel_events = o.steel_events + 1
            elseif owner[e.bullet] == 7 then
              o.turret_brick = o.turret_brick + 1
            end
          end
        end
        for _, b in ipairs(w.bullets) do
          if
            owner[b.id] == 7
            and terrain.box_hits(w.cells, b.x, b.y, b.size, b.size, terrain.OVER)
          then
            o.turret_forest[b.id] = true
          end
        end
        for i = 1, 2 do
          local t = w.tanks[i]
          if t.slide_dir and not sliding[i] then
            o.slides = o.slides + 1
          end
          sliding[i] = t.slide_dir
        end
        o.blocks[#o.blocks + 1] = count(w.cells, "block")
        o.partial_end = w.cells[partial]
      end,
    }))
    o.world = res.world
    return o
  end

  it("records the showcase arena's id and level 3, and verifies", function()
    assert.are.equal("g3_showcase", r.arena)
    assert.are.equal(arena.id(built()), r.arena_id)
    assert.are.equal(3, r.player_level)
    assert.are.equal(ACTIVE.id, r.tuning_id)
    assert.is_true(#r.checkpoints >= 20)
    assert.is_true(replay.verify(r, ACTIVE, { resolve_arena = levels.read_arena }))
  end)

  it("exercises the showcase: shots, brick incl. the partial piece, steel, dummies", function()
    local o = observe()
    -- both players and the turret fire
    assert.is_true(o.shots[1] >= 6 and o.shots[2] >= 6, "both players fire")
    assert.is_true(o.shots[7] >= 4, "the turret fires on its schedule")
    -- brick (incl. the partial half-tile piece) and power-shot steel
    assert.is_true(o.destroyed.brick >= 40)
    assert.are.equal(terrain.CODE.brick, o.partial_at_start)
    assert.are_not.equal(terrain.CODE.brick, o.partial_end, "the partial piece broke")
    assert.is_true(o.steel_events >= 2 and o.destroyed.steel >= 8, "level-3 shots break steel")
    -- every skinned target dummy (tanks 3-6) is hit at least twice and
    -- counts it; nobody hits the turret or a player; no friendly hits
    for id = 3, 6 do
      assert.is_true((o.hits[id] or 0) >= 2, "dummy " .. id)
      assert.are.equal(o.hits[id], o.world.tanks[id].hits)
      assert.is_true(o.world.tanks[id].present, "dummies are never destroyed")
    end
    assert.is_nil(o.hits[1])
    assert.is_nil(o.hits[2])
    assert.is_nil(o.hits[7])
    assert.are.equal(0, o.friendly)
  end)

  it("exercises the turret through the forest into brick, an ice slide, a solid X", function()
    local o = observe()
    local through = 0
    for _ in pairs(o.turret_forest) do
      through = through + 1
    end
    assert.is_true(through >= 4, "turret shots crossing the forest")
    assert.is_true(o.turret_brick >= 2, "turret shots breaking its brick block")
    assert.is_true(o.slides >= 1, "an ice slide")
    for _, n in ipairs(o.blocks) do
      assert.are.equal(16, n) -- the X block never changes
    end
  end)
end)
