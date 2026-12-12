-- The pure parts of the G5 render-check scenarios (src/app/render_check_g5.lua):
-- scenario names, the worst-case budget verdict and the stamp-batch run count.
-- The drawing itself needs the real app (tools/render_check.sh, make
-- render-check), which also proves them against real LÖVE draw calls.

local g5 = require("src.app.render_check_g5")
local perf = require("src.app.perf")

describe("render-check scenarios", function()
  it("parses only scenario: names and builds a rules-2 stage record", function()
    assert.is_nil(g5.parse("tests/fixtures/replays/stage01_g5_clear.lua"))
    local s = g5.parse("scenario:worst_case")
    assert.are.equal("worst_case", s.name)
    assert.are.same({ 2, 2, 2 }, { s.replay.stage, s.replay.players, s.replay.rules })
    assert.are.equal(s.def.ticks, #s.frames)
    assert.are.same({}, s.replay.item_kinds)
    local sh = g5.parse("scenario:shovel")
    assert.are.same({ 1, 1, 2 }, { sh.replay.stage, sh.replay.players, sh.replay.rules })
    local r3 = g5.parse("scenario:worst_case_r3")
    assert.are.same({ 2, 2, 3 }, { r3.replay.stage, r3.replay.players, r3.replay.rules })
    assert.has_error(function()
      g5.parse("scenario:nope")
    end)
  end)

  it("checks the worst-case frame against the unchanged perf budgets", function()
    local B = perf.BUDGET
    assert.are.equal(100, B.draw_calls)
    assert.are.equal(12, B.canvas_switches)
    local ok = g5.budget_problems(
      { drawcalls = 100, canvasswitches = 12 },
      { drawcalls = 98, canvasswitches = 12 },
      B
    )
    assert.are.same({}, ok)
    local over = table.concat(
      g5.budget_problems(
        { drawcalls = 101, canvasswitches = 13 },
        { drawcalls = 96, canvasswitches = 13 },
        B
      ),
      "; "
    )
    assert.matches("101 draw calls > 100", over)
    assert.matches("13 canvas switches > 12", over)
    assert.matches("items atlas adds 5 batches > 4", over)
    assert.are.equal(4, g5.ITEMS_BATCHES_MAX)
  end)

  it("counts stamp batches as runs of one image into one canvas", function()
    local light, other, atlas, extra = {}, {}, {}, {}
    local one = {
      { canvas = other, image = extra },
      { canvas = light, image = atlas },
      { canvas = light, image = atlas },
      { canvas = light, image = atlas },
      { canvas = other, image = extra },
    }
    assert.are.equal(1, g5.runs(one, light, atlas))
    -- a stamp from another image splits the pass into two batches
    local split = {
      { canvas = light, image = atlas },
      { canvas = light, image = extra },
      { canvas = light, image = atlas },
    }
    assert.are.equal(2, g5.runs(split, light, atlas))
    -- the same image into another canvas is not this pass
    assert.are.equal(0, g5.runs(one, other, atlas))
    assert.are.equal(3, g5.draws_into(one, light))
  end)
end)
