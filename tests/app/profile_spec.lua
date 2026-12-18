local P = require("tests.app.product_helpers")
local model = P.model

describe("G8 local profile model", function()
  it("keeps the top ten in each mode in score order, then achievement order", function()
    local value = model.defaults()
    for sequence = 1, 12 do
      model.finish(value, sequence, 1, 1, false, 100)
    end
    local changed, rank = model.finish(value, 13, 1, 1, false, 200)
    assert.is_true(changed)
    assert.are.equal(1, rank)
    assert.are.equal(10, #value.scores[1])
    assert.are.equal(9, value.scores[1][10].order)
    model.finish(value, 14, 2, 1, false, P.tuning.score_max * 2)
    assert.are.equal(1, #value.scores[2])
    local parsed, status = model.decode(model.encode(value, 14))
    assert.are.equal("ok", status)
    assert.are.same(value, parsed.payload)
  end)

  it(
    "advances an unranked co-op campaign independently and records completion without a score",
    function()
      local value = model.defaults()
      assert.is_true(model.install(value, 2, 50))
      assert.is_false(model.install(value, 2, 10))
      assert.is_true(model.finish(value, 1, 2, 50, true))
      assert.are.same(
        { { highest_stage = 1, completed = false }, { highest_stage = 50, completed = true } },
        value.progress
      )
      assert.are.same({ {}, {} }, value.scores)
      assert.is_true(model.validate(value, 1))
    end
  )

  it("rejects malformed, unordered, duplicate and out-of-range values", function()
    local value = model.defaults()
    assert.is_nil(model.decode('return os.execute("false")'))
    assert.is_nil(model.decode(string.rep(" ", 65537)))
    assert.is_true(model.validate(value, 1))
    value.scores[1] =
      { { score = P.tuning.score_max + 1, order = 1, stage = 1, completed = false } }
    assert.is_false(model.validate(value, 1))
    value.scores[1][1].score = 1
    value.scores[1][2] = { score = 0, order = 1, stage = 1, completed = false }
    assert.is_false(model.validate(value, 2))
    value.scores[1][2].order = 2
    value.scores[1][2].score = 2
    assert.is_false(model.validate(value, 2))
    value.scores[1][2] = nil
    value.progress[1].completed = true
    assert.is_false(model.validate(value, 2))
  end)
end)
