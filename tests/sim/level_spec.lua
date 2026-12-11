-- Level loader, profiles and validator (G2 plan §11, G2-D6): every valid
-- fixture loads, every invalid fixture fails with its rule's message, the
-- loader never executes level text, marker parsing, reachability, the
-- battlefield shape and the arena selection rule.

local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local validate = require("tools.validate_levels")
local level = require("src.sim.level")
local hq = require("src.sim.hq")
local serialize = require("src.core.serialize")
local terrain = require("src.sim.terrain")
local units = require("src.sim.units")
local sim = require("src.sim.sim")
local H = require("tests.sim.helpers")

local DIR = "tests/fixtures/levels/"

local function profile_of_fixture(path)
  return path:match("/(%a+)_[%w_]+%.lua$")
end

local function map_text(rows, header)
  local out = { "return {", header or '  name = "t",', "  map = {" }
  for _, r in ipairs(rows) do
    out[#out + 1] = '    "' .. r .. '",'
  end
  out[#out + 1] = "  },"
  out[#out + 1] = "}"
  return table.concat(out, "\n")
end

local EMPTY = string.rep(".", 26)
local function arena_rows(edits)
  local rows = {}
  for r = 1, 26 do
    rows[r] = EMPTY
  end
  rows[25] = "11" .. string.rep(".", 20) .. "22.."
  rows[26] = rows[25]
  for r, row in pairs(edits or {}) do
    rows[r] = row
  end
  return rows
end

describe("level fixtures", function()
  it("loads every valid fixture with its profile", function()
    local files = fs.list_files(DIR .. "valid", "%.lua$")
    assert.is_true(#files >= 4)
    for _, path in ipairs(files) do
      local built, problems = level.parse(fs.read(path), profile_of_fixture(path))
      assert.is_truthy(built, path .. ": " .. table.concat(problems or {}, "; "))
    end
  end)

  it("rejects every invalid fixture with the message of its rule", function()
    local files = fs.list_files(DIR .. "invalid", "%.lua$")
    assert.is_true(#files >= 30)
    for _, path in ipairs(files) do
      local text = fs.read(path)
      local expect = assert(text:match("\n%-%- expect: ([^\n]+)"), path .. ": no expect line")
      local built, problems = level.parse(text, profile_of_fixture(path))
      assert.is_nil(built, path)
      local found = false
      for _, p in ipairs(problems) do
        found = found or p:find(expect, 1, true) ~= nil
      end
      assert.is_true(
        found,
        path .. ": expected '" .. expect .. "', got: " .. table.concat(problems, "; ")
      )
    end
  end)

  it("validates the same campaign map as an arena only without campaign rules", function()
    -- the arena profile forbids H and E, and the campaign keys
    local built, problems = level.parse(fs.read(DIR .. "valid/campaign_basic.lua"), "arena")
    assert.is_nil(built)
    assert.is_true(#problems >= 3)
  end)
end)

describe("level loader", function()
  it("never executes level text", function()
    _G.__level_pwned = nil
    for _, text in ipairs({
      "return (function() __level_pwned = true; return {} end)()",
      'return { name = "x", map = loadstring("__level_pwned = true") }',
      "\27LuaJ",
      "__level_pwned = true return {}",
      "return { name = [[x]] }",
    }) do
      local built, problems = level.parse(text, "arena")
      assert.is_nil(built)
      assert.matches("^level: ", problems[1])
    end
    assert.is_nil(_G.__level_pwned)
  end)

  it("rejects oversized text before parsing", function()
    local text = map_text(arena_rows()) .. "\n-- " .. string.rep("x", level.MAX_BYTES)
    local built, problems = level.parse(text, "arena")
    assert.is_nil(built)
    assert.are.same({ "level: input too large" }, problems)
  end)

  it("maps every terrain character to its code at 2 x 2 cells", function()
    local rows = arena_rows({ [1] = ".XBSWFI" .. string.rep(".", 19) })
    local built = assert(level.parse(map_text(rows), "arena"))
    local n = units.CELLS
    for c, ch in ipairs({ ".", "X", "B", "S", "W", "F", "I" }) do
      for dy = 0, 1 do
        for dx = 0, 1 do
          local i = dy * n + (c - 1) * 2 + dx + 1
          assert.are.equal(terrain.CHAR[ch], built.cells[i], ch)
        end
      end
    end
  end)

  it("parses 2 x 2 marker blocks row-major; markers are empty ground", function()
    -- "EEEEEE" over two rows is three side-by-side blocks
    local rows =
      arena_rows({ [1] = "EEEEEE" .. string.rep(".", 20), [2] = "EEEEEE" .. string.rep(".", 20) })
    local _, problems = level.parse(map_text(rows), "arena")
    assert.matches("got 3", table.concat(problems, ";"))
    -- a 2 x 2 block offset by one row and column is still one block
    rows = arena_rows({ [4] = "..22" .. string.rep(".", 22), [5] = "..22" .. string.rep(".", 22) })
    rows[25], rows[26] = "11" .. string.rep(".", 24), "11" .. string.rep(".", 24)
    local built = assert(level.parse(map_text(rows), "arena"))
    assert.are.same(
      { 256, 384, "up" },
      { built.entities[2].x, built.entities[2].y, built.entities[2].facing }
    )
    assert.are.same({ 0, 3072 }, { built.entities[1].x, built.entities[1].y })
    assert.are.equal(terrain.EMPTY, built.cells[H.idx(4, 6)])
    -- a stray third row of the same marker is an error
    rows[6] = "..22" .. string.rep(".", 22)
    local _, p2 = level.parse(map_text(rows), "arena")
    assert.matches("not a complete 2 x 2 block", table.concat(p2, ";"))
  end)

  it("returns the battlefield shape world.new accepts, players first, then dummies", function()
    local built = assert(level.parse(fs.read(DIR .. "valid/arena_basic.lua"), "arena"))
    local kinds = {}
    for i, e in ipairs(built.entities) do
      kinds[i] = e.kind .. (e.slot and tostring(e.slot) or "")
    end
    assert.are.same({ "player1", "player2", "target", "turret" }, kinds)
    local w = sim.new({ arena = built, tuning = H.tuning() })
    assert.are.equal(4, #w.tanks)
    assert.are.same({}, sim.violations(w))
    -- campaign: hq and enemy spawns, used by world.new since G4
    local c = assert(level.parse(fs.read(DIR .. "valid/campaign_basic.lua"), "campaign"))
    assert.are.same({ x = 1536, y = 3072 }, c.hq)
    assert.are.same(
      { 0, 1536, 3072 },
      { c.enemy_spawns[1].x, c.enemy_spawns[2].x, c.enemy_spawns[3].x }
    )
    assert.are.equal("down", c.enemy_spawns[1].facing)
    assert.are.same({ "campaign", 7, "winter" }, { c.meta.profile, c.meta.id, c.meta.env })
    -- G4 (G4_PLAN §15.5): a stage needs its player count; in 1P the P2 tank
    -- does not exist
    assert.has_error(function()
      sim.new({ arena = c, tuning = H.tuning() })
    end, "world: players (1 or 2) required for a stage")
    local w2 = sim.new({ arena = c, tuning = H.tuning(), players = 2 })
    assert.are.equal(2, #w2.tanks)
    assert.are.same({ x = 1536, y = 3072, alive = true }, w2.hq)
    local w1 = sim.new({ arena = c, tuning = H.tuning(), players = 1 })
    assert.are.equal(1, #w1.tanks)
    assert.are.equal(1, w1.tanks[1].slot)
    assert.are.same({}, sim.violations(w1))
  end)

  -- Review finding: the campaign name is a display name ("Opening Gate",
  -- TECHNICAL_DESIGN §9); only arena names must be identifiers.
  it("accepts a campaign display name and keeps arena names identifiers", function()
    local text = fs.read(DIR .. "valid/campaign_basic.lua")
    local spaced = text:gsub('name = "fixture_campaign"', 'name = "Opening Gate"')
    local built, problems = level.parse(spaced, "campaign")
    assert.is_truthy(built, table.concat(problems or {}, "; "))
    assert.are.equal("Opening Gate", built.name)
    local arena_text = fs.read(DIR .. "valid/arena_basic.lua")
      :gsub('"fixture_arena"', '"Opening Gate"')
    local _, p2 = level.parse(arena_text, "arena")
    assert.matches("name: identifier expected", p2[1])
  end)

  it("reachability: brick is passable, steel and water block", function()
    local grid = {}
    for r = 0, 25 do
      grid[r] = {}
      for c = 0, 25 do
        grid[r][c] = "."
      end
    end
    for c = 0, 25 do
      grid[12][c] = "S"
    end
    assert.is_false(level.reachable(grid, { 0, 0 }, { 12, 24 }))
    grid[12][5], grid[12][6] = "B", "B"
    assert.is_true(level.reachable(grid, { 0, 0 }, { 12, 24 }))
    grid[12][5] = "W" -- a 1-half-tile gap is too narrow for a tank
    assert.is_false(level.reachable(grid, { 0, 0 }, { 12, 24 }))
  end)
end)

describe("strict level arrays (review P2-1)", function()
  local TARGET = '{ kind = "target", x = 1, y = 1, facing = "down" }'
  local base = fs.read(DIR .. "valid/arena_basic.lua")

  local function parse_with_dummies(lua)
    local text = base:gsub("  dummies = {.-\n  },\n", function()
      return lua
    end)
    return level.parse(text, "arena")
  end

  it("treats an absent dummies field as none, and any other non-table value as an error", function()
    local built = assert(parse_with_dummies(""))
    assert.are.equal(2, #built.entities)
    for _, v in ipairs({ "false", "true", "0", '"none"' }) do
      local b, problems = parse_with_dummies("  dummies = " .. v .. ",\n")
      assert.is_nil(b, v)
      assert.are.same({ "dummies: list of at most 14 expected" }, problems, v)
    end
  end)

  it('never converts key types: the string "1" is not the index 1', function()
    local _, problems = parse_with_dummies(
      '  dummies = {\n    ["1"] = { kind = "target", x = 1, y = 1, facing = "down" },\n  },\n'
    )
    assert.are.same({ 'dummies: unexpected key "1" (a list expected)' }, problems)
    local _, p2 = parse_with_dummies(
      "  dummies = {\n    [1] = "
        .. TARGET
        .. ',\n    [2.5] = { kind = "target", x = 5, y = 1, facing = "down" },\n  },\n'
    )
    assert.are.same({ "dummies: unexpected key [2.5] (a list expected)" }, p2)
  end)

  it("accepts explicit contiguous indices like a plain list", function()
    local built = assert(
      parse_with_dummies(
        '  dummies = {\n    [2] = { kind = "turret", x = 22, y = 0, facing = "left" },\n    [1] = '
          .. TARGET
          .. ",\n  },\n"
      )
    )
    assert.are.same({ "target", "turret" }, { built.entities[3].kind, built.entities[4].kind })
  end)

  it("reports bad keys in a deterministic (sorted) order", function()
    local _, problems =
      parse_with_dummies("  dummies = {\n    zeta = 1,\n    alpha = 2,\n    [9] = 3,\n  },\n")
    assert.are.same({
      'dummies: unexpected key "alpha" (a list expected)',
      'dummies: unexpected key "zeta" (a list expected)',
      "dummies: unexpected key [9] (a list expected)",
    }, problems)
  end)

  it("keeps every shipped level and its arena identity", function()
    local built = assert(level.load_arena("g2_terrain", levels.read_arena))
    assert.are.equal("8b30c45c", require("src.sim.arena").id(built)) -- recorded by the G2 goldens
    assert.are.same({}, (validate.check_tree()))
  end)
end)

describe("arena selection and the validator", function()
  it("resolves config arenas with the G1 loader and others through the reader", function()
    local g1 = level.load_arena("g1_arena")
    assert.are.equal("g1_arena", g1.name)
    local read = function(name)
      assert.are.equal("fixture_arena", name)
      return fs.read(DIR .. "valid/arena_basic.lua")
    end
    assert.are.equal("fixture_arena", level.load_arena("fixture_arena", read).name)
    assert.has_error(function()
      level.load_arena("fixture_arena")
    end) -- no reader
    assert.has_error(function()
      level.load_arena("other", function()
        return fs.read(DIR .. "valid/arena_basic.lua") -- declares fixture_arena
      end)
    end)
    assert.has_error(function()
      level.load_arena("missing", levels.read_arena)
    end)
  end)

  it("validates every file under levels/ by its location", function()
    local problems, n = validate.check_tree()
    assert.are.same({}, problems)
    assert.is_true(n >= 1)
    assert.are.same({ "campaign", 7 }, { levels.profile_of("levels/07.lua") })
    assert.are.same(
      { "arena", "g2_terrain" },
      { levels.profile_of("levels/arenas/g2_terrain.lua") }
    )
    assert.is_nil(levels.profile_of("levels/notes.lua"))
    assert.is_nil(levels.profile_of("levels/7.lua"))
  end)

  -- Review finding: a Finder .DS_Store under levels/ must not fail make validate
  it("ignores hidden files but still flags other files outside the level locations", function()
    assert.is_true(validate.hidden("levels/arenas/.DS_Store"))
    assert.is_true(validate.hidden("levels/.01.lua.swp"))
    assert.is_false(validate.hidden("levels/arenas/g2_terrain.lua"))
    local dir = os.tmpname()
    os.remove(dir)
    os.execute("mkdir -p '" .. dir .. "/arenas'")
    local function put(rel, text)
      local f = assert(io.open(dir .. "/" .. rel, "wb"))
      f:write(text)
      f:close()
    end
    put("arenas/.DS_Store", "\0\0\0\1Bud1")
    put("notes.txt", "x")
    local problems, n = validate.check_tree(dir)
    os.execute("rm -rf '" .. dir .. "'")
    assert.are.equal(1, n) -- notes.txt only; .DS_Store is skipped
    assert.are.equal(1, #problems)
    assert.matches("notes.txt: not a level file location", problems[1])
  end)

  it("checks that a campaign file's id and an arena file's name match the file name", function()
    local p = validate.check_file(DIR .. "valid/campaign_basic.lua", "campaign", 8)
    assert.matches("does not match the file name %(08%)", p[1])
    assert.are.same({}, validate.check_file(DIR .. "valid/campaign_basic.lua", "campaign", 7))
    p = validate.check_file(DIR .. "valid/arena_basic.lua", "arena", "g2_terrain")
    assert.matches("does not match the file name", p[1])
  end)
end)

-- Cell array of a campaign map given as rows of half-tile characters (the
-- loader's own mapping; markers are empty ground), read from fixture text
-- without running level.parse (so it also works for a map that V-S rejects).
local function cells_of_text(text)
  local data = assert(serialize.decode(text, { max_bytes = level.MAX_BYTES }))
  local n = units.CELLS
  local cells = {}
  for r = 0, 25 do
    for c = 0, 25 do
      local ch = data.map[r + 1]:sub(c + 1, c + 1)
      local code = terrain.CHAR[ch] or terrain.EMPTY
      if level.MARKERS[ch] then
        code = terrain.EMPTY
      end
      for dr = 0, 1 do
        for dc = 0, 1 do
          cells[(r * 2 + dr) * n + c * 2 + dc + 1] = code
        end
      end
    end
  end
  return cells, data
end

local HQ_BOX = { x = 1536, y = 3072 } -- half-tile (12, 24)

describe("HQ enclosure (G5 plan 5.6.1)", function()
  -- the table of G5_PLAN 5.6.1: block, half-tile, cells x, cells y
  local PLAN = {
    { 11, 23, 22, 23, 46, 47 },
    { 12, 23, 24, 25, 46, 47 },
    { 13, 23, 26, 27, 46, 47 },
    { 14, 23, 28, 29, 46, 47 },
    { 11, 24, 22, 23, 48, 49 },
    { 14, 24, 28, 29, 48, 49 },
    { 11, 25, 22, 23, 50, 51 },
    { 14, 25, 28, 29, 50, 51 },
  }

  it("is the eight blocks of the plan, in list order", function()
    assert.are.equal(#PLAN, #hq.ENCLOSURE)
    for i, row in ipairs(PLAN) do
      assert.are.same({ row[1], row[2] }, hq.ENCLOSURE[i], "block " .. i)
    end
  end)

  it("is exported unchanged by the level module (single source)", function()
    assert.are.equal(hq.ENCLOSURE, level.HQ_ENCLOSURE)
  end)

  it("lists the 32 cells of the plan table in ascending order", function()
    local want = {}
    for _, row in ipairs(PLAN) do
      for cy = row[5], row[6] do
        for cx = row[3], row[4] do
          want[#want + 1] = cy * units.CELLS + cx + 1
        end
      end
    end
    table.sort(want)
    local got = hq.enclosure_cells()
    assert.are.equal(32, #got)
    assert.are.same(want, got)
    for i = 2, #got do
      assert.is_true(got[i - 1] < got[i])
    end
  end)

  it("surrounds the HQ box without containing any of its cells", function()
    local inside = {}
    for _, idx in ipairs(hq.enclosure_cells()) do
      inside[idx] = true
    end
    for cy = 48, 51 do
      for cx = 24, 27 do
        assert.is_nil(inside[cy * units.CELLS + cx + 1])
      end
    end
  end)

  it("is brick at load and clear of every spawn in every file under levels/", function()
    local campaign = 0
    for _, path in ipairs(fs.list_files("levels", "%.lua$")) do
      local profile = levels.profile_of(path)
      if profile == "campaign" then
        campaign = campaign + 1
        local built = assert(level.parse(fs.read(path), "campaign"), path)
        for _, idx in ipairs(hq.enclosure_cells()) do
          assert.are.equal(terrain.CODE.brick, built.cells[idx], path .. " cell " .. idx)
        end
        local spawns = {}
        for _, e in ipairs(built.entities) do
          if e.kind == "player" then
            spawns[#spawns + 1] = e
          end
        end
        for _, e in ipairs(built.enemy_spawns) do
          spawns[#spawns + 1] = e
        end
        assert.are.equal(5, #spawns, path)
        for _, sp in ipairs(spawns) do
          for _, b in ipairs(hq.ENCLOSURE) do
            local overlaps = sp.x < b[1] * 128 + 128
              and b[1] * 128 < sp.x + units.TANK
              and sp.y < b[2] * 128 + 128
              and b[2] * 128 < sp.y + units.TANK
            assert.is_false(overlaps, path .. ": spawn overlaps an enclosure block")
          end
        end
      end
    end
    assert.is_true(campaign >= 2)
  end)
end)

describe("V-S: the enclosure never disconnects the map (G5 plan 5.6.8, F2)", function()
  -- The check the plan rules out: reachability from the union of the spawns.
  -- Returns the set of non-enclosure nodes reachable from `spawns` (node
  -- indices) in the open graph, and in the closed graph.
  local function union_reach(g, spawns)
    local function bfs(passable)
      local seen, queue, head = {}, {}, 1
      for _, k in ipairs(spawns) do
        if passable[k] then
          seen[k] = true
          queue[#queue + 1] = k
        end
      end
      while head <= #queue do
        local cur = queue[head]
        head = head + 1
        local i, j = (cur - 1) % g.nodes, math.floor((cur - 1) / g.nodes)
        for _, d in ipairs({ { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }) do
          local ni, nj = i + d[1], j + d[2]
          local nk = nj * g.nodes + ni + 1
          if
            ni >= 0
            and nj >= 0
            and ni < g.nodes
            and nj < g.nodes
            and passable[nk]
            and not seen[nk]
          then
            seen[nk] = true
            queue[#queue + 1] = nk
          end
        end
      end
      return seen
    end
    return bfs(g.open), bfs(g.closed)
  end

  -- The union check: every non-enclosure node the spawns reach in the open
  -- graph is also reached in the closed graph.
  local function union_check_passes(g, spawns)
    local open_seen, closed_seen = union_reach(g, spawns)
    for k in pairs(open_seen) do
      if not g.touches[k] and not closed_seen[k] then
        return false
      end
    end
    return true
  end

  local function node(i, j)
    return j * 25 + i + 1
  end

  it("passes both shipped stages", function()
    for id = 1, 2 do
      local built = level.load_stage(id, levels.read_stage)
      assert.are.same({}, level.check_enclosure_connectivity(built.cells, built.hq), "stage " .. id)
    end
  end)

  it("is part of the campaign profile, so validate_levels reports it", function()
    local path = DIR .. "invalid/campaign_enclosure_bridge.lua"
    local problems = validate.check_file(path, "campaign")
    assert.is_true(#problems >= 1)
    assert.matches("closing the HQ enclosure disconnects", problems[1], 1, true)
    assert.are.same({}, validate.check_file(DIR .. "valid/campaign_wall_gap.lua", "campaign"))
  end)

  it("passes an open map and a wall with a gap", function()
    local cells = cells_of_text(fs.read(DIR .. "valid/campaign_basic.lua"))
    assert.are.same({}, level.check_enclosure_connectivity(cells, HQ_BOX))
    cells = cells_of_text(fs.read(DIR .. "valid/campaign_wall_gap.lua"))
    assert.are.same({}, level.check_enclosure_connectivity(cells, HQ_BOX))
  end)

  it("rejects a map whose only link between two regions runs through the enclosure", function()
    local cells = cells_of_text(fs.read(DIR .. "invalid/campaign_enclosure_bridge.lua"))
    local problems = level.check_enclosure_connectivity(cells, HQ_BOX)
    assert.are.equal(1, #problems)
    -- first node of the left region and the first node of the right one
    assert.matches("half-tile col 0 row 0 and col 14 row 0", problems[1], 1, true)
  end)

  it("is not what a union of reachability from the spawns would catch", function()
    local cells = cells_of_text(fs.read(DIR .. "invalid/campaign_enclosure_bridge.lua"))
    local g = level.enclosure_graphs(cells, HQ_BOX)
    local left, right = node(8, 24), node(16, 24) -- the player spawns, one per region
    -- a single spawn exposes the split: the open graph reaches the far region, the closed one not
    assert.is_false(union_check_passes(g, { left }))
    -- with a spawn in each region the union of reachability is unchanged by closing the enclosure:
    -- the union check passes, yet two positions connected now are cut off once it closes
    assert.is_true(union_check_passes(g, { left, right }))
    assert.is_true(#level.check_enclosure_connectivity(cells, HQ_BOX) >= 1)
  end)

  it("ignores enclosure positions and uses them only as passage", function()
    -- an empty map: every non-enclosure position stays connected around the ring
    local cells = {}
    for i = 1, units.CELLS * units.CELLS do
      cells[i] = terrain.EMPTY
    end
    assert.are.same({}, level.check_enclosure_connectivity(cells, HQ_BOX))
    local g = level.enclosure_graphs(cells, HQ_BOX)
    assert.is_true(g.open[node(11, 22)])
    assert.is_true(g.touches[node(11, 22)])
    assert.is_false(g.closed[node(11, 22)])
    assert.is_false(g.touches[node(9, 22)])
    assert.is_false(g.open[node(12, 24)]) -- overlaps the HQ, in both graphs
    assert.is_false(g.closed[node(12, 24)])
  end)

  it("treats brick as passable and steel, water and the block as blocking", function()
    local function wall_with(code)
      local cells = {}
      for i = 1, units.CELLS * units.CELLS do
        cells[i] = terrain.EMPTY
      end
      for cy = 0, 43 do -- a wall over cell columns 24-27 from the top down to cell row 43
        for cx = 24, 27 do
          cells[cy * units.CELLS + cx + 1] = code
        end
      end
      return cells
    end
    -- brick: the wall is passable, so closing the ring still leaves the regions joined through it
    assert.are.same({}, level.check_enclosure_connectivity(wall_with(terrain.CODE.brick), HQ_BOX))
    for _, name in ipairs({ "steel", "water", "block" }) do
      local problems = level.check_enclosure_connectivity(wall_with(terrain.CODE[name]), HQ_BOX)
      assert.is_true(#problems >= 1, name)
    end
  end)
end)
