-- Controller slot ownership, focus and handover (G6_PLAN §7, §17.2-§17.4).
-- Mocked joysticks: SANDBOX evidence only (C5); the physical behaviour is
-- recorded in docs/acceptance/G6-macos.md. The mapper is used unchanged to
-- prove that no stale stick or fire state crosses an ownership boundary.

local bindings = require("config.bindings")
local mapper = require("src.input.mapper")

local function pad(name)
  return {
    name = name,
    held = {},
    axes = { leftx = 0, lefty = 0 },
    connected = true,
    gamepad = true,
    isGamepad = function(self) -- luacheck: ignore 212
      return self.gamepad
    end,
    isConnected = function(self) -- luacheck: ignore 212
      return self.connected
    end,
    isGamepadDown = function(self, b)
      return self.held[b] == true
    end,
    getGamepadAxis = function(self, a)
      return self.axes[a]
    end,
  }
end

describe("input.devices slot ownership (mocked joysticks)", function()
  local saved_love, held_keys, joysticks, devices_mod, d, m

  -- presses a pad button the way LÖVE does: held state plus the callback
  local function press(_, p, b)
    p.held[b] = true
    d:gamepadpressed(p, b)
  end
  local function release(_, p, b)
    p.held[b] = nil
    d:gamepadreleased(p, b)
  end
  local function tick()
    return m:update(d:sample())
  end
  local function settle(n)
    local f
    for _ = 1, n or 2 do
      f = tick()
    end
    return f
  end
  local function notices()
    return d:take_notices()
  end

  before_each(function()
    saved_love = _G.love
    held_keys, joysticks = {}, {}
    _G.love = {
      keyboard = {
        isDown = function(k)
          return held_keys[k] == true
        end,
      },
      joystick = {
        getJoysticks = function()
          return joysticks
        end,
      },
    }
    package.loaded["src.input.devices"] = nil
    package.loaded["src.input.slots"] = nil
    devices_mod = require("src.input.devices")
    d = devices_mod.new(bindings)
    m = mapper.new(bindings)
  end)

  after_each(function()
    _G.love = saved_love
  end)

  describe("assignment (R1-R3)", function()
    it("the first pad is P1, the second P2, by ownership", function()
      local a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      assert.are.same({ "wait", "wait" }, d:status())
      settle()
      assert.are.same({ "ok", "ok" }, d:status())
      press(nil, b, "dpup")
      local f = tick()
      assert.are.equal("up", f[2].dir)
      assert.is_nil(f[1].dir)
    end)

    it("a duplicate add is ignored (the start-up re-announcement)", function()
      local a = pad("A")
      joysticks = { a }
      d = devices_mod.new(bindings)
      d:joystick_added(a)
      d:joystick_added(a)
      assert.are.same({ "wait", "none" }, d:status())
      assert.are.equal(0, d.slots:spares())
    end)

    it("a pad that is not a gamepad is unsupported and never drives anything", function()
      local a = pad("raw")
      a.gamepad = false
      d:joystick_added(a)
      assert.are.same({ "UNSUPPORTED PAD" }, notices())
      assert.are.same({ "none", "none" }, d:status())
      press(nil, a, "dpup")
      assert.is_nil(settle()[1].dir)
    end)

    it("a third pad is an unassigned spare and drives nobody", function()
      local a, b, c = pad("A"), pad("B"), pad("C")
      for _, p in ipairs({ a, b, c }) do
        d:joystick_added(p)
      end
      settle()
      assert.are.equal(1, d.slots:spares())
      press(nil, c, "dpleft")
      local f = tick()
      assert.is_nil(f[1].dir)
      assert.is_nil(f[2].dir)
    end)

    it("pads announced at start-up are assigned in order", function()
      local a, b = pad("A"), pad("B")
      joysticks = { a, b }
      d = devices_mod.new(bindings)
      settle()
      assert.are.same({ "ok", "ok" }, d:status())
    end)
  end)

  describe("sticky slots in 2P (R2, R5)", function()
    local a, b
    before_each(function()
      a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      settle()
      notices()
    end)

    it("disconnecting P1 never shifts P2", function()
      d:joystick_removed(a)
      assert.are.same({ "P1 PAD LOST" }, notices())
      assert.are.same({ "lost", "ok" }, d:status())
      press(nil, b, "dpright")
      local f = tick()
      assert.are.equal("right", f[2].dir)
      assert.is_nil(f[1].dir)
    end)

    it("the owner returns to its own slot, neutral first", function()
      d:joystick_removed(a)
      notices()
      a.held.dpup = true -- held while it is plugged back in
      d:joystick_added(a)
      assert.is_nil(settle(3)[1].dir) -- quarantined: nothing, not even the held D-pad
      assert.are.same({ "PAD NEUTRAL FIRST" }, notices())
      a.held.dpup = nil
      tick() -- neutral: becomes active
      assert.are.same({ "P1 PAD BACK" }, notices())
      press(nil, a, "dpdown")
      assert.are.equal("down", tick()[1].dir)
    end)

    it("a new pad goes to nobody while both slots are owned: it is a spare", function()
      d:joystick_removed(a)
      local c = pad("C")
      d:joystick_added(c)
      assert.are.same({ "P1 PAD LOST", "PAD 1 SPARE: PRESS FIRE TO JOIN" }, notices())
      assert.are.same({ "lost", "ok" }, d:status())
      press(nil, c, "dpup")
      assert.is_nil(settle()[1].dir) -- movement alone never claims
    end)

    it("an explicit claim replaces the reserved owner, who then returns as a spare", function()
      d:joystick_removed(a)
      local c = pad("C")
      d:joystick_added(c)
      notices()
      settle() -- C reads neutral: armed
      press(nil, c, "a")
      assert.are.same({ "P1 PAD JOINED" }, notices())
      release(nil, c, "a")
      settle()
      assert.are.same({ "P1 PAD READY" }, notices())
      assert.are.same({ "ok", "ok" }, d:status())
      -- the former owner comes back: it is a spare now, P1 stays with C
      d:joystick_added(a)
      assert.are.equal(1, d.slots:spares())
      press(nil, a, "dpup")
      assert.is_nil(settle()[1].dir)
      press(nil, c, "dpleft")
      assert.are.equal("left", tick()[1].dir)
    end)
  end)

  describe("C1: the participating player count", function()
    it("1P: a different pad is never auto-assigned to the inactive P2", function()
      d:set_players(1)
      local a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      settle()
      assert.are.same({ "ok" }, d:status())
      assert.are.equal(1, d.slots:spares())
      press(nil, b, "dpup")
      assert.is_nil(settle()[2].dir)
    end)

    it("1P: a neutral spare claims a vacant P1 with fire; no restart needed", function()
      d:set_players(1)
      local a, b = pad("A"), pad("B")
      d:joystick_added(a)
      settle()
      d:joystick_removed(a) -- the P1 controller dies
      d:joystick_added(b) -- another model
      settle() -- neutral: armed
      notices()
      press(nil, b, "a")
      release(nil, b, "a")
      settle()
      assert.are.same({ "ok" }, d:status())
      press(nil, b, "dpup")
      assert.are.equal("up", tick()[1].dir)
    end)

    it("1P: an attached P1 owner cannot be displaced by a spare's fire", function()
      d:set_players(1)
      local a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      settle()
      press(nil, b, "a")
      release(nil, b, "a")
      settle()
      press(nil, a, "dpright")
      assert.are.equal("right", tick()[1].dir)
      assert.are.equal(1, d.slots:spares()) -- B is still a spare
    end)

    it("2 -> 1: the slot-2 owner becomes a spare; 1 -> 2: the slot starts empty", function()
      local a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      settle()
      d:set_players(1)
      settle()
      assert.are.same({ "ok" }, d:status())
      assert.are.equal(1, d.slots:spares())
      press(nil, b, "dpup")
      assert.is_nil(settle()[2].dir)
      d:set_players(2)
      assert.are.equal("none", d:status()[2]) -- empty: B is not moved automatically
      b.held.dpup = nil
      settle()
      press(nil, b, "a") -- B claims the empty slot by fire
      release(nil, b, "a")
      settle(2)
      assert.are.same({ "ok", "ok" }, d:status())
    end)

    it("a count change neutralises: held buttons and queued events are dropped", function()
      local a = pad("A")
      d:joystick_added(a)
      settle()
      press(nil, a, "dpup")
      d:set_players(1)
      assert.is_nil(tick()[1].dir)
      assert.is_nil(tick()[1].dir)
    end)

    it("the same count is a no-op", function()
      local a = pad("A")
      d:joystick_added(a)
      settle()
      d:set_players(2)
      press(nil, a, "dpup")
      assert.are.equal("up", tick()[1].dir)
    end)
  end)

  describe("C3: handover and stale state", function()
    local a, b
    before_each(function()
      a, b = pad("A"), pad("B")
      d:joystick_added(a)
      d:joystick_added(b)
      settle()
    end)

    it("the claiming fire press is never a shot, not even through polled state", function()
      d:joystick_removed(a)
      local c = pad("C")
      d:joystick_added(c)
      settle()
      press(nil, c, "a") -- claim; the button stays held
      for _ = 1, 5 do
        local f = tick()
        assert.is_false(f[1].fire)
        assert.is_false(f[1].fire_pressed)
      end
      release(nil, c, "a")
      tick() -- neutral: active
      local f = tick()
      assert.is_false(f[1].fire)
      press(nil, c, "a")
      f = tick()
      assert.is_true(f[1].fire_pressed)
    end)

    it("attach and detach within one sampling interval leave no trace", function()
      d:joystick_removed(a)
      local c = pad("C")
      c.held.dpup = true
      d:joystick_added(c)
      d:gamepadpressed(c, "dpup")
      d:joystick_removed(c)
      local f = tick()
      assert.is_nil(f[1].dir)
      assert.is_nil(f[2].dir)
    end)

    it(
      "disconnect and reconnect of the same object before the next tick drops its events",
      function()
        press(nil, a, "dpup") -- an event while active
        d:joystick_removed(a)
        d:joystick_added(a) -- same object, quarantined, event discarded
        a.held.dpup = nil
        local f = tick()
        assert.is_nil(f[1].dir)
        f = tick()
        assert.is_nil(f[1].dir)
      end
    )

    it("a disconnected owner's held direction and fire disappear on the next sample", function()
      press(nil, a, "dpleft")
      press(nil, a, "a")
      local f = tick()
      assert.are.equal("left", f[1].dir)
      assert.is_true(f[1].fire)
      d:joystick_removed(a)
      f = tick()
      assert.is_nil(f[1].dir)
      assert.is_false(f[1].fire)
      assert.is_false(f[1].fire_pressed)
    end)

    it("stick hysteresis does not cross an ownership boundary", function()
      a.axes.leftx = 0.5
      assert.are.equal("right", tick()[1].dir) -- engaged on A
      d:joystick_removed(a)
      assert.is_nil(tick()[1].dir)
      local c = pad("C")
      d:joystick_added(c)
      settle()
      press(nil, c, "a")
      release(nil, c, "a")
      settle(2)
      -- 0.3 would stay engaged through A's hysteresis (release 0.25) but not
      -- a fresh pad: below the dead zone it must read neutral
      c.axes.leftx = 0.3
      assert.is_nil(tick()[1].dir)
    end)

    it("the action edge does not cross: a held fire cannot fake a fresh press", function()
      press(nil, a, "a")
      assert.is_true(tick()[1].fire_pressed)
      assert.is_false(tick()[1].fire_pressed) -- held: no new edge
      d:joystick_removed(a)
      tick()
      a.held.a = true -- still held when it returns
      d:joystick_added(a)
      for _ = 1, 4 do
        local f = tick()
        assert.is_false(f[1].fire)
        assert.is_false(f[1].fire_pressed)
      end
    end)

    it(
      "an event recorded before a reset is never delivered after the pad is active again",
      function()
        local ev = d.slots:button(a, "press", "dpup") -- recorded while active
        assert.is_truthy(ev)
        d.slots:reset() -- focus loss, a count change ...
        d.slots:sample() -- the pad reads neutral: active again, same owner
        assert.are.equal("ok", d:status()[1])
        assert.is_false(d.slots:deliverable(ev)) -- the epoch moved on
      end
    )

    it(
      "several spares pressing fire in one interval: the first wins, the rest stay spares",
      function()
        d:joystick_removed(a)
        local c, e = pad("C"), pad("E")
        d:joystick_added(c)
        d:joystick_added(e)
        settle()
        press(nil, c, "a")
        press(nil, e, "a")
        assert.are.equal(1, d.slots:spares())
        release(nil, c, "a")
        release(nil, e, "a")
        settle(2)
        press(nil, c, "dpup")
        assert.are.equal("up", tick()[1].dir)
        press(nil, e, "dpdown")
        assert.are.equal("up", tick()[1].dir) -- E drives nobody
      end
    )

    it("a spare must read neutral before its fire can claim", function()
      d:joystick_removed(a)
      local c = pad("C")
      c.held.a = true -- plugged in with fire already held
      d:joystick_added(c)
      d:gamepadpressed(c, "a")
      tick()
      assert.are.same({ "lost", "ok" }, d:status())
    end)

    it("the independent keyboard keeps working through every pad change", function()
      held_keys.w = true
      d:keypressed("w", "w", false)
      assert.are.equal("up", tick()[1].dir)
      d:joystick_removed(a)
      assert.are.equal("up", tick()[1].dir)
      d:joystick_added(a)
      assert.are.equal("up", tick()[1].dir)
      held_keys.w = nil
      d:keyreleased("w")
      assert.is_nil(tick()[1].dir)
    end)

    it("pad and keyboard of one player share one last-pressed-wins stack", function()
      held_keys.w = true
      d:keypressed("w", "w", false)
      press(nil, a, "dpright")
      assert.are.equal("right", tick()[1].dir) -- the later press wins across devices
    end)
  end)

  describe("C2: the focus lifecycle", function()
    local a
    before_each(function()
      a = pad("A")
      d:joystick_added(a)
      settle()
    end)

    it("focus loss drops pending events and neutralises the frame at once", function()
      held_keys.w = true
      d:keypressed("w", "w", false)
      press(nil, a, "a")
      d:focus(false)
      local f = tick()
      assert.is_nil(f[1].dir)
      assert.is_false(f[1].fire)
      assert.is_false(f[1].fire_pressed)
    end)

    it("input while unfocused is dropped, not accumulated", function()
      d:focus(false)
      d:keypressed("space", "space", false)
      d:keyreleased("space")
      d:keypressed("w", "w", false)
      press(nil, a, "dpup")
      assert.are.equal(0, #d.events) -- nothing is queued for later delivery
      held_keys.w = true
      for _ = 1, 3 do
        local f = tick()
        assert.is_nil(f[1].dir)
        assert.is_false(f[1].fire_pressed)
      end
      held_keys.w = nil
      a.held.dpup = nil
      d:focus(true)
      local f = tick()
      assert.is_nil(f[1].dir) -- nothing was banked for later
      assert.is_false(f[1].fire_pressed)
    end)

    it(
      "a key held through the focus change causes no phantom press until it is released",
      function()
        d:focus(false)
        held_keys.space = true -- pressed while away, still down on return
        d:keypressed("space", "space", false) -- dropped
        d:focus(true)
        for _ = 1, 3 do
          local f = tick()
          assert.is_false(f[1].fire)
          assert.is_false(f[1].fire_pressed)
        end
        held_keys.space = nil
        tick() -- seen up: suppression ends
        held_keys.space = true
        d:keypressed("space", "space", false)
        assert.is_true(tick()[1].fire_pressed) -- a real press behaves normally
      end
    )

    it("a key pressed again after the return clears its suppression at once", function()
      held_keys.d = true
      d:focus(false)
      d:focus(true)
      assert.is_nil(tick()[1].dir)
      d:keyreleased("d")
      held_keys.d = nil
      d:keypressed("d", "d", false)
      held_keys.d = true
      assert.are.equal("right", tick()[1].dir)
    end)

    it("pads stay quarantined after the return until they are neutral", function()
      d:focus(false)
      a.held.dpup = true -- held through the whole absence
      d:focus(true)
      for _ = 1, 3 do
        assert.is_nil(tick()[1].dir)
      end
      a.held.dpup = nil
      tick()
      press(nil, a, "dpdown")
      assert.are.equal("down", tick()[1].dir)
    end)

    it("joystick add and remove are still tracked while unfocused", function()
      d:focus(false)
      d:joystick_removed(a)
      local c = pad("C")
      d:joystick_added(c)
      d:focus(true)
      -- P1's pad is gone (slot reserved); the new pad took the never-owned P2
      assert.are.same({ "lost", "wait" }, d:status())
    end)

    it("repeated focus calls are idempotent", function()
      d:focus(true)
      d:focus(false)
      d:focus(false)
      d:focus(true)
      d:focus(true)
      assert.is_nil(tick()[1].dir)
    end)
  end)

  describe("bindings (G6 D8)", function()
    it("a pad's Start is unbound: it can neither pause nor quit", function()
      assert.are.same({}, bindings.gamepad.pause)
      local a = pad("A")
      d:joystick_added(a)
      settle()
      press(nil, a, "start")
      local f = tick()
      assert.is_false(f[1].pause_pressed)
      assert.is_false(f[2].pause_pressed)
    end)

    it("the keyboard pause keys keep their meaning until the G8 pause screen", function()
      held_keys.escape = true
      d:keypressed("escape", "escape", false)
      assert.is_true(tick()[1].pause_pressed)
    end)
  end)
end)
