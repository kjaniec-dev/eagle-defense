local purity = require("tools.lib.render_purity")
local fs = require("tools.lib.fs")

local function check(src)
  return purity.check_source("fake.lua", src)
end

-- Asserts exactly one problem, on `line`, whose text contains `needle`.
local function assert_one(problems, line, needle)
  assert.are.equal(1, #problems, table.concat(problems, "\n"))
  assert.are.equal(("fake.lua:%d:"):format(line), problems[1]:match("^fake%.lua:%d+:"))
  assert.is_truthy(problems[1]:find(needle, 1, true), problems[1])
end

describe("presentation purity (static check, G3 plan §7.5)", function()
  describe("the real tree", function()
    it("every presentation file passes", function()
      local checked = 0
      for _, dir in ipairs(purity.DIRS) do
        for _, path in ipairs(fs.list_files(dir, "%.lua$")) do
          checked = checked + 1
          assert.are.same({}, purity.check_source(path, assert(fs.read(path))), path)
        end
      end
      -- src/render alone has several modules; an empty scan proves nothing.
      assert.is_true(checked >= 5)
    end)

    it("the real render code exercises the rules it passes", function()
      -- layout.lua reads the world in loops and requires a read-only sim
      -- helper; if the checker ignored loops or requires it would still
      -- pass, so these are asserted against its source directly.
      local src = assert(fs.read("src/render/layout.lua"))
      assert.is_truthy(src:find('require("src.sim.terrain")', 1, true))
      assert.is_truthy(src:find("ipairs(world.tanks)", 1, true))
      -- The same file with one injected world write is caught.
      local bad = src:gsub("if t%.present then", "t.present = false\n    if t.present then", 1)
      local p = purity.check_source("src/render/layout.lua", bad)
      assert.are.equal(1, #p, table.concat(p, "\n"))
      assert.is_truthy(p[1]:find("assigns into world state (t.present...)", 1, true))
    end)

    it("every src/sim module is classified as read-only or refused", function()
      local files = fs.list_files("src/sim", "%.lua$")
      assert.is_true(#files > 0)
      for _, path in ipairs(files) do
        local name = path:match("([%w_]+)%.lua$")
        local ro, mut = purity.SIM_READ_ONLY[name], purity.SIM_MUTATORS[name]
        assert.is_true(
          (ro ~= nil) ~= (mut ~= nil),
          "classify src/sim/" .. name .. ".lua exactly once"
        )
      end
    end)
  end)

  describe("harmless code passes", function()
    it("reads of the world, local state and read-only helpers", function()
      local src = table.concat({
        'local terrain = require("src.sim.terrain")',
        "local units = require 'src.sim.units'",
        'local geom = require("src.sim.geom")',
        'local view = require("src.render.layout")',
        "local M = {}",
        "function M.draw(st, world)",
        "  local w = st.world",
        "  local out = { w = w, tanks = {} }",
        "  out.count = #world.tanks",
        "  d = { world = world }",
        "  st.world = w",
        "  world = nil",
        "  for _, t in ipairs(w.tanks) do",
        "    out.tanks[#out.tanks + 1] = { x = t.x, y = t.y }",
        "    if t.x == 1 or t.y <= 2 or t.x ~= 3 then out.hit = true end",
        "  end",
        "  local step = math.floor(world.tick / 4)",
        "  local label = 'a' ..step",
        "  table.insert(out.tanks, 1)",
        "  return out, step, label",
        "end",
        "return M",
      }, "\n")
      assert.are.same({}, check(src))
    end)

    it("ignores comments and strings", function()
      local src = table.concat({
        '-- require("src.sim.sim") and sim.step(w) and world.x = 1',
        "--[[ world.tanks[1].x = 5",
        "     package.loaded ]]",
        'local s = "world.tick = 3; sim.step(w)"',
        "local l = [==[ w.cells[1] = 0 ]==]",
        "local q = 'require(\"src.sim.world\")'",
      }, "\n")
      assert.are.same({}, check(src))
    end)
  end)

  describe("negative regressions (each is reported with file and line)", function()
    it("a require of a mutator module", function()
      assert_one(check('local x = 1\nlocal sim = require("src.sim.sim")\n'), 2, "src.sim.sim")
      assert_one(check("\n\nlocal world = require 'src.sim.world'"), 3, "src.sim.world")
      assert_one(check("local m = require [[src/sim/move]]"), 1, "src/sim/move")
      assert_one(check('local b = require("src.sim.bullets")'), 1, "src.sim.bullets")
      assert_one(check('local d = require("src.sim.destruction")'), 1, "src.sim.destruction")
      assert_one(check('local r = require("src.sim.replay")'), 1, "src.sim.replay")
    end)

    it("a require of an unclassified sim module fails closed", function()
      assert_one(check('local a = require("src.sim.newthing")'), 1, "not classified")
    end)

    it("a dynamic require or package.loaded", function()
      assert_one(check('local name = "src.sim.sim"\nlocal s = require(name)'), 2, "non-literal")
      assert_one(check('local s = package.loaded["src.sim.sim"]'), 1, "package.loaded")
    end)

    it("the wall clock as an animation clock (rule 5)", function()
      assert_one(check("local t = 0\nlocal f = os.clock() % 8"), 2, "wall clock")
      assert_one(check("local f = os . time()"), 1, "os.time")
      assert_one(check("local now = love.timer.getTime()"), 1, "love.timer")
      assert.are.same({}, check("-- os.clock() in a comment\nlocal s = 'love.timer'"))
    end)

    it("a call of world / sim step", function()
      local src = "local M = {}\nfunction M.tick(st)\n  st.sim.step(st.world, {})\nend\n"
      assert_one(check(src), 3, "step")
      assert_one(check("\nworld:step()"), 2, "step")
      assert_one(check("local f = ctx . step { }"), 1, "step")
    end)

    it("world.tanks[1].x = 5", function()
      local src = "local M = {}\nfunction M.draw(world)\n  world.tanks[1].x = 5\nend\n"
      assert_one(check(src), 3, "world.tanks.x")
    end)

    it("other direct writes into the world", function()
      assert_one(check("w.tick = 0"), 1, "assigns into world state")
      assert_one(check("\nworld[1] = 0"), 2, "assigns into world state")
      assert_one(check("st.world.cells[3] = 0"), 1, "st.world.cells")
      assert_one(check("d.w.tanks[2].hits = 9"), 1, "d.w.tanks.hits")
      assert_one(check("local a, b = 1, 2\na, world.tick = 3, 4"), 2, "world.tick")
    end)

    it("writes through aliases of world data", function()
      assert_one(check("local t = world.tanks[1]\nt.x = 5"), 2, "t.x")
      assert_one(
        check("local tanks = w.tanks\nlocal t = tanks[1]\n\nt.facing = 'up'"),
        4,
        "t.facing"
      )
      local loop = "for _, b in ipairs(world.bullets) do\n  b.dir = 'left'\nend"
      assert_one(check(loop), 2, "b.dir")
      assert_one(check("local cells = st.world.cells\ncells[5] = 0"), 2, "cells")
    end)

    it("table mutators and rawset on world state", function()
      assert_one(check("table.insert(world.bullets, {})"), 1, "table.insert")
      assert_one(check("\ntable.remove(w.tanks)"), 2, "table.remove")
      assert_one(check("local t = world.tanks\ntable.sort(t, f)"), 2, "table.sort")
      assert_one(check("rawset(world, 'tick', 1)"), 1, "rawset")
    end)

    it("reports every violation in source order", function()
      local src = 'local s = require("src.sim.sim")\nworld.tick = 1\ns.step(world, {})\n'
      local p = check(src)
      assert.are.equal(3, #p)
      assert.is_truthy(p[1]:match("^fake%.lua:1:"))
      assert.is_truthy(p[2]:match("^fake%.lua:2:"))
      assert.is_truthy(p[3]:match("^fake%.lua:3:"))
    end)
  end)

  describe("scan", function()
    it("keeps the line layout and blanks comments and string contents", function()
      local src = 'a = "x\\"y" -- c\n--[[\n]] b = [[\nz]]'
      local keep, code = purity.scan(src)
      assert.are.equal(#src, #keep)
      assert.are.equal(#src, #code)
      assert.are.equal('a = "x\\"y"     \n    \n   b = [[\nz]]', keep)
      assert.are.equal('a = "    "     \n    \n   b = [[\n ]]', code)
    end)
  end)
end)
