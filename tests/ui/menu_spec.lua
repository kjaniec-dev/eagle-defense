local gfx = require("tests.render.gfx_stub")
local menu = require("src.ui.menu")
local text = require("src.ui.text")

describe("G8 product menu text and focus", function()
  it("keeps the active marker distinct and important copy within the canvas", function()
    local rec = gfx.new()
    local lg = rec.love.graphics
    lg.translate = function() end
    lg.scale = function() end
    local old = _G.love
    _G.love = rec.love
    require("src.render.atlas").reset()
    local draws = {}
    local draw, draw_right = text.draw, text.draw_right
    text.draw = function(_, copy, x, y, face, color)
      draws[#draws + 1] = { copy, x, y, color, text.width(copy, face) }
    end
    text.draw_right = function(g, copy, x, y, face, color)
      text.draw(g, copy, x - text.width(copy, face), y, face, color)
    end
    local ok, err = pcall(menu.draw, lg, {
      id = "setup",
      title = "Local Co-op",
      source = "gamepad",
      focus = 2,
      rows = {
        { label = "P1 device", value = "Keyboard" },
        { label = "New Game", detail = "Start at Stage 01. Eligible for local high scores." },
        { label = "Continue", disabled = true, value = "Locked" },
      },
    })
    text.draw, text.draw_right = draw, draw_right
    require("src.render.atlas").reset()
    _G.love = old
    assert(ok, err)
    local has_marker, has_locked, has_pad
    for _, entry in ipairs(draws) do
      assert.is_true(entry[2] >= 0 and entry[2] + entry[5] <= 640 and entry[3] < 360)
      has_marker = rec.counts.rectangle >= 6
      has_locked = has_locked or entry[1] == "Locked" and entry[4] == "metal4"
      has_pad = has_pad or entry[1]:match("A SELECT") ~= nil
    end
    assert.is_true(has_marker and has_locked and has_pad)
  end)
end)
