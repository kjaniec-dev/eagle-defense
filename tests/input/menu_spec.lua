local menu = require("src.input.menu")
local P = require("tests.app.product_helpers")

describe("fixed product menu actions", function()
  it("accepts one action per sample and repeats only directions on the app clock", function()
    local held = {}
    local input = menu.new(function(key)
      return held[key]
    end)
    input:key("down", true)
    held.down = true
    input:key("return", true)
    assert.are.equal("down", input:sample(0, {}, {}).action)
    assert.is_nil(input:sample(0.29, {}, {}))
    assert.are.equal("down", input:sample(0.02, {}, {}).action)
    assert.is_nil(input:sample(0.09, {}, {}))
    assert.are.equal("down", input:sample(0.02, {}, {}).action)
    input:key("down", false)
    input:key("return", false)
    input:key("return", true)
    assert.are.equal("confirm", input:sample(0.1, {}, {}).action)
    assert.is_nil(input:sample(1, {}, {}))
  end)

  it("preserves pad ownership and discards queued and held edges on a context switch", function()
    local pad = P.pad()
    local input = menu.new(function()
      return false
    end)
    local pads, owners = { pad }, { false, pad }
    input:reset(pads)
    input:sample(0, pads, owners)
    input:button(pad, "a", true)
    pad.buttons.a = true
    assert.are.same(
      { action = "confirm", source = "gamepad", name = "a", owner = 2, pad = pad },
      input:sample(0, pads, owners)
    )
    input:button(pad, "b", true) -- queued under the old screen
    input:reset(pads)
    assert.is_nil(input:sample(1, pads, owners))
    pad.buttons.a = false
    input:sample(0, pads, owners)
    pad.axes.lefty = -1
    assert.are.equal("up", input:sample(0, pads, owners).action)
    input:reset(pads)
    assert.is_nil(input:sample(1, pads, owners))
    pad.axes.lefty = 0
    input:sample(0, pads, owners)
    input:button(pad, "b", true)
    assert.are.equal("back", input:sample(0, pads, owners).action)
  end)
end)
