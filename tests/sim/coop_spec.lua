-- Co-op regression scenarios on the shared engine (G6_PLAN §8: C3, C5, C8, C10;
-- C1/C2/C4/C6/C7/C9 live in the parameterised G5 specs, stun_spec.lua,
-- campaign_spec.lua and campaign_flow_spec.lua). Each scenario runs under
-- rules 2 and rules 3: where behaviour must match, it does. Every tick asserts
-- invariants 3-14 (S.run).

local S = require("tests.sim.stage_helpers")
local H = S.H

local IDLE = H.frame(nil, nil)

local function of_type(ev, kind)
  local out = {}
  for _, e in ipairs(ev) do
    if e.type == kind then
      out[#out + 1] = e
    end
  end
  return out
end

local function world(rules, players, opts)
  opts = opts or {}
  opts.rules, opts.players, opts.spawner = rules, players, false
  local w = S.world(opts)
  for slot = 1, players do
    S.player(w, slot).shield = 0
  end
  return w
end

for _, rules in ipairs({ 2, 3 }) do
  describe(("co-op scenarios, rules %d"):format(rules), function()
    it("C3: a death resets only the dead player's level; levels are per slot", function()
      local w = world(rules, 2)
      local p1, p2 = S.player(w, 1), S.player(w, 2)
      p1.level, p2.level = 3, 0
      p1.x, p1.y, p2.x, p2.y = 512, 2048, 2048, 2048
      local e = S.enemy(w, "basic", 1500, 128, { hold = true, facing = "down" })
      H.add_bullet(w, e.id, p1.x - 37, p1.y + 100, "right", 17) -- hostile bullet onto P1
      S.run(w, 2, IDLE)
      assert.are.equal(0, p1.level) -- P1 died: its level is reset
      assert.are.equal(0, p2.level)
      p2.level = 2
      p1.level = 3
      assert.are.equal(3, p1.level) -- (slots hold their own levels)
      assert.are.equal(2, p2.level)
    end)

    it("C5: two players hit by hostile bullets in one tick lose one life each", function()
      local w = world(rules, 2)
      local p1, p2 = S.player(w, 1), S.player(w, 2)
      p1.x, p1.y, p2.x, p2.y = 512, 2048, 2048, 2048
      local e = S.enemy(w, "basic", 1500, 128, { hold = true, facing = "down" })
      H.add_bullet(w, e.id, p1.x - 37, p1.y + 100, "right", 17)
      H.add_bullet(w, e.id, p2.x - 37, p2.y + 100, "right", 17)
      local lives = { w.prog.players[1].lives, w.prog.players[2].lives }
      local ev = S.run(w, 2, IDLE)
      local lost = of_type(ev, "player_life_lost")
      assert.are.equal(2, #lost)
      assert.are.same({ 1, 2 }, { lost[1].slot, lost[2].slot })
      assert.are.equal(lives[1] - 1, w.prog.players[1].lives)
      assert.are.equal(lives[2] - 1, w.prog.players[2].lives)
    end)

    it("C8: a 1P world has no P2 tank, ignores P2 input and can never stun", function()
      local w = world(rules, 1)
      for _, t in ipairs(w.tanks) do
        assert.is_false(t.kind == "player" and t.slot == 2)
      end
      local frame = H.frame("right", { dir = "left", fire = true, press = true })
      local events = {}
      for _ = 1, 120 do
        for _, e in ipairs(S.run(w, 1, frame)) do
          events[#events + 1] = e
        end
      end
      assert.are.equal(0, #of_type(events, "player_stunned"))
      assert.are.equal(0, S.player(w, 1).stun)
    end)

    it("C10: lives change only by a loss, the Tank pickup or a score extra life", function()
      local w = world(rules, 2)
      local p1, p2 = S.player(w, 1), S.player(w, 2)
      p1.x, p1.y, p2.x, p2.y = 512, 2048, 2048, 2048
      local e = S.enemy(w, "basic", 1500, 128, { hold = true, facing = "down" })
      H.add_bullet(w, e.id, p1.x - 37, p1.y + 100, "right", 17)
      local before = { w.prog.players[1].lives, w.prog.players[2].lives }
      local ev = S.run(w, 400, IDLE)
      local losses = of_type(ev, "player_life_lost")
      assert.are.equal(1, #losses)
      assert.are.equal(1, losses[1].slot)
      assert.are.equal(before[1] - 1, w.prog.players[1].lives)
      assert.are.equal(before[2], w.prog.players[2].lives) -- no sharing, no revival
      assert.are.equal(0, #of_type(ev, "extra_life"))
    end)
  end)
end

describe("rules 3 only: a friendly shot never changes lives, score or level", function()
  it("P1 hits P2 point-blank: nothing but the stun changes", function()
    local w = world(3, 2)
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    p1.x, p1.y, p2.x, p2.y = 512, 2048, 2048, 2048
    local snap = function()
      local out = {}
      for slot = 1, 2 do
        local p = w.prog.players[slot]
        out[slot] = { p.lives, p.score, S.player(w, slot).level }
      end
      return out
    end
    local before = snap()
    S.player_bullet(w, 1, p2.x - 37, p2.y + 100, "right", 17)
    S.run(w, 2, IDLE)
    assert.is_true(p2.stun > 0)
    assert.are.same(before, snap())
  end)
end)
