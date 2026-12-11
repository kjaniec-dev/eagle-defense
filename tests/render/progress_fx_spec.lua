-- G5 presentation phases (src/render/progress_fx.lua; G5_PLAN §8.4, F4):
-- every flash is a function of the sim tick (or an authoritative counter)
-- and the flash mode; full, reduced and off each behave as ART_DIRECTION
-- §2.6 says. Pure: no graphics.

local fxm = require("src.render.fx")
local pfx = require("src.render.progress_fx")

local MODES = fxm.FLASH_MODES

describe("progress_fx: carrier ramp (red <-> white / crimson / steady red)", function()
  it("full alternates red and white every 12 ticks", function()
    for tick = 0, 11 do
      assert.are.equal("red", pfx.carrier_ramp(tick, "full"))
    end
    for tick = 12, 23 do
      assert.are.equal("white", pfx.carrier_ramp(tick, "full"))
    end
    assert.are.equal("red", pfx.carrier_ramp(24, "full"))
  end)

  it("reduced never shows white: red <-> crimson", function()
    local seen = {}
    for tick = 0, 95 do
      seen[pfx.carrier_ramp(tick, "reduced")] = true
    end
    assert.is_true(seen.red and seen.crimson)
    assert.is_nil(seen.white)
  end)

  it("off is a steady red accent (essential feedback), never a pulse", function()
    for tick = 0, 95 do
      assert.are.equal("red", pfx.carrier_ramp(tick, "off"))
    end
  end)

  it("full never flashes faster than 3 times a second", function()
    -- a white phase starts at most every 24 ticks (2.5 Hz)
    local starts, last = {}, "red"
    for tick = 0, 239 do
      local r = pfx.carrier_ramp(tick, "full")
      if r == "white" and last ~= "white" then
        starts[#starts + 1] = tick
      end
      last = r
    end
    for i = 2, #starts do
      assert.is_true(starts[i] - starts[i - 1] >= 20)
    end
  end)
end)

describe("progress_fx: which ramp a tank shows", function()
  local function enemy(carrier)
    return { kind = "enemy", carrier = carrier }
  end

  it("a carrier flashes, the Clock tints the other enemies, players never tint", function()
    assert.are.equal("red", pfx.tank_ramp(enemy(true), 0, "full", 0))
    assert.are.equal("ice", pfx.tank_ramp(enemy(false), 0, "full", 5))
    assert.is_nil(pfx.tank_ramp(enemy(false), 0, "full", 0))
    assert.is_nil(pfx.tank_ramp({ kind = "player", carrier = nil }, 0, "full", 5))
    assert.is_nil(pfx.tank_ramp({ kind = "turret" }, 0, "full", 5))
  end)

  it("a carrier keeps its red cue while the Clock runs", function()
    for _, mode in ipairs(MODES) do
      for tick = 0, 47 do
        assert.are.equal(pfx.carrier_ramp(tick, mode), pfx.tank_ramp(enemy(true), tick, mode, 300))
      end
    end
  end)

  it("the Clock tint does not depend on the flash mode (it is not a flash)", function()
    for _, mode in ipairs(MODES) do
      assert.are.equal("ice", pfx.tank_ramp(enemy(false), 33, mode, 1))
    end
  end)
end)

describe("progress_fx: pulse, shield and grenade", function()
  it("the power-up pulses between its two frames; off holds frame 1", function()
    assert.are.equal(1, pfx.pulse_frame(0, "full"))
    assert.are.equal(2, pfx.pulse_frame(12, "full"))
    assert.are.equal(1, pfx.pulse_frame(24, "reduced"))
    for tick = 0, 60 do
      assert.are.equal(1, pfx.pulse_frame(tick, "off"))
    end
  end)

  it("the shield shimmers over 3 frames, slower when reduced, steady when off", function()
    local function frames(mode)
      local seen, changes, last = {}, 0, nil
      for tick = 0, 119 do
        local f = pfx.shield_frame(tick, mode)
        seen[f] = true
        if f ~= last then
          changes = changes + 1
        end
        last = f
      end
      return seen, changes
    end
    local full, n_full = frames("full")
    local reduced, n_reduced = frames("reduced")
    local off, n_off = frames("off")
    assert.is_true(full[1] and full[2] and full[3])
    assert.is_true(reduced[1] and reduced[2] and reduced[3])
    assert.is_true(n_reduced < n_full)
    assert.are.equal(1, n_off)
    assert.is_true(off[1] and not off[2])
  end)

  it(
    "the grenade flash lasts at most 6 ticks: full 50 % then 25 %, reduced dim, off none",
    function()
      assert.are.equal(6, pfx.GRENADE_TICKS)
      local function looks(mode)
        local out = {}
        for left = pfx.GRENADE_TICKS, 1, -1 do
          out[#out + 1] = pfx.grenade_look(left, mode) or "-"
        end
        return table.concat(out, ",")
      end
      assert.are.equal("half,half,half,quarter,quarter,quarter", looks("full"))
      assert.are.equal("dim,dim,dim,-,-,-", looks("reduced"))
      assert.are.equal("-,-,-,-,-,-", looks("off"))
      assert.is_nil(pfx.grenade_look(0, "full"))
    end
  )
end)

describe("progress_fx: shovel warning window and HUD bar", function()
  local shovel = { left = 0, blocks = {} }

  it("draws only inside the last shovel_warning_ticks, never when expired", function()
    local out = {}
    shovel.left = 181
    assert.is_nil(pfx.shovel_warning(out, shovel, 180, 0, "full"))
    shovel.left = 180
    assert.is_truthy(pfx.shovel_warning(out, shovel, 180, 0, "full"))
    shovel.left = 1
    assert.is_truthy(pfx.shovel_warning(out, shovel, 180, 0, "full"))
    shovel.left = 0
    assert.is_nil(pfx.shovel_warning(out, shovel, 180, 0, "full"))
  end)

  it("blinks from the tick: full 12, reduced 30, off never", function()
    local out = {}
    shovel.left = 100
    local function on(mode, tick)
      local w = pfx.shovel_warning(out, shovel, 180, tick, mode)
      return w and w.on
    end
    assert.is_false(on("full", 0))
    assert.is_true(on("full", 12))
    assert.is_false(on("full", 24))
    assert.is_false(on("reduced", 29))
    assert.is_true(on("reduced", 30))
    assert.is_nil(on("off", 0))
    assert.is_nil(on("off", 30))
  end)

  it("the HUD bar flashes in the window only; off holds orange", function()
    assert.are.equal("steel5", pfx.shovel_bar_color(500, 180, 8, "full"))
    assert.are.equal("steel5", pfx.shovel_bar_color(0, 180, 8, "full"))
    assert.are.equal("orange", pfx.shovel_bar_color(100, 180, 0, "full"))
    assert.are.equal("white", pfx.shovel_bar_color(100, 180, 8, "full"))
    assert.are.equal("orange", pfx.shovel_bar_color(100, 180, 8, "reduced"))
    assert.are.equal("red", pfx.shovel_bar_color(100, 180, 30, "reduced"))
    for tick = 0, 59 do
      assert.are.equal("orange", pfx.shovel_bar_color(100, 180, tick, "off"))
    end
  end)

  it("phases depend on the tick alone: the same tick gives the same answer", function()
    for _, mode in ipairs(MODES) do
      for tick = 0, 200, 7 do
        assert.are.equal(pfx.carrier_ramp(tick, mode), pfx.carrier_ramp(tick, mode))
        assert.are.equal(pfx.shield_frame(tick, mode), pfx.shield_frame(tick, mode))
        assert.are.equal(pfx.pulse_frame(tick, mode), pfx.pulse_frame(tick, mode))
      end
    end
  end)
end)

describe("progress_fx stun tint (G6)", function()
  local pfx = require("src.render.progress_fx")

  it("a stunned player gets the ice ramp, steady in every flash mode and tick", function()
    for _, mode in ipairs({ "full", "reduced", "off" }) do
      for _, tick in ipairs({ 0, 5, 12, 33, 100 }) do
        assert.are.equal("ice", pfx.tank_ramp({ kind = "player", stun = 1 }, tick, mode, 0), mode)
        assert.are.equal("ice", pfx.tank_ramp({ kind = "player", stun = 180 }, tick, mode, 7), mode)
      end
    end
  end)

  it("an unstunned player, or one with no stun field (rules 1 and 2), has no tint", function()
    assert.is_nil(pfx.tank_ramp({ kind = "player", stun = 0 }, 0, "full", 0))
    assert.is_nil(pfx.tank_ramp({ kind = "player" }, 0, "full", 5))
  end)
end)
