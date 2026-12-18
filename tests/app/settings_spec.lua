local P = require("tests.app.product_helpers")
local settings = require("src.app.settings")
local storage = require("src.app.profile_store")

describe("G8 applied settings and recovery", function()
  local original
  before_each(function()
    original = _G.love
  end)
  after_each(function()
    _G.love = original
  end)

  it(
    "validates and relaunches the complete settings snapshot and retains CLI precedence",
    function()
      local x = P.new()
      x:tick()
      x:button("Settings")
      local draft = x.menu.draft
      draft.fullscreen, draft.vsync, draft.scale_mode, draft.fps_limit = true, false, "fit", 144
      draft.preset, draft.bloom, draft.crt, draft.flash = "cinematic", false, true, "off"
      draft.shake, draft.reduced_motion, draft.interpolation = true, true, true
      draft.master, draft.music, draft.sfx = 55, 0, 25
      draft.bindings.keyboard[2].pause = { "m" }
      draft.bindings.gamepad[2].pause = { "y" }
      x:button("Apply")
      local actual = storage.open(x.fs, P.model).value.settings
      assert.are.same(draft, actual)
      local y = P.new(x.fs)
      assert.are.equal("fit", y.applied.scale_mode)
      assert.are.equal(144, y.applied.fps_limit)
      assert.is_false(y.applied.shake)
      assert.is_false(y.applied.interpolation)
      assert.are.same({ "y" }, y.devices.bindings.gamepad[2].pause)
      local cli = settings.effective(actual, {
        vsync = true,
        fps_explicit = true,
        crt = false,
        scale_mode = "integer",
      })
      assert.is_true(cli.vsync)
      assert.is_false(cli.crt)
      assert.are.equal(0, cli.fps_limit)
      assert.are.equal("integer", cli.scale_mode)
      assert.is_true(actual.crt)
    end
  )

  it("rolls a refused display apply back and retains the draft and applied profile", function()
    local x = P.new()
    x:tick()
    x:button("Settings")
    x.menu.window.reject = true
    x.menu.draft.fullscreen = true
    x.menu.draft.flash = "off"
    x:button("Apply")
    assert.are.equal(2, x.menu.window.calls)
    assert.is_false(x.menu.window.mode.fullscreen)
    assert.are.equal("full", x.applied.flash)
    assert.are.equal("off", x.menu.draft.flash)
    assert.matches("Display mode could not be applied", x.menu:model().status)
    assert.are.equal(0, x.fs.writes)
    x:tap("escape")
    assert.are.equal("discard", x.menu:model().id)
    x:button("Discard")
    assert.are.equal("title", x.menu:model().id)
  end)

  it("retains a settings edit after a failed apply write and retries the same snapshot", function()
    local x = P.new()
    x:tick()
    x:button("Settings")
    x.menu.draft.flash = "off"
    x.fs.writable = function()
      return false
    end
    x:button("Apply")
    assert.are.equal("off", x.applied.flash)
    assert.matches("save pending", x.menu:model().status)
    x:button("Settings")
    x.fs.writable = nil
    x:button("Retry save")
    assert.are.equal("off", storage.open(x.fs, P.model).value.settings.flash)
  end)

  it("allows binding capture and keeps the original when a key is in use", function()
    local x = P.new()
    x:tick()
    x:button("Settings")
    x:button("Controls")
    x:button("P2 keyboard")
    x:button("pause")
    x:button("Binding 1")
    x:tap("p")
    assert.matches("already controls P1 pause", x.menu:model().status)
    assert.are.same({ "backspace" }, x.menu.draft.bindings.keyboard[2].pause)
    x:tap("m")
    assert.are.equal("alternatives", x.menu:model().id)
    assert.are.same({ "m" }, x.menu.draft.bindings.keyboard[2].pause)
    x:tap("escape")
    x:tap("escape")
    x:tap("escape")
    x:button("Apply")
    x:start(2)
    x:tap("m")
    assert.are.equal("pause", x.menu:model().id)
  end)
end)
