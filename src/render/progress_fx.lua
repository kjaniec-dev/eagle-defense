-- G5 presentation phases (G5_PLAN §8.4, F4). Pure Lua: no `love`. Every
-- function answers "what shows on this sim tick" from the tick (or an
-- authoritative counter such as `prog.shovel.left`) and the flash mode
-- ("full", "reduced" or "off", ART_DIRECTION §2.6), never from wall time,
-- so a presentation at any frame rate shows the same thing per tick.
--
--   * power-up pulse: 2 frames of the items atlas. `off` holds frame 1
--     (no transient pulse; the item itself is always visible).
--   * shield: 3 shimmer frames. full 4 ticks per frame, reduced 12, off a
--     steady first frame.
--   * carrier ramp: full red <-> white (12 ticks each, a 24-tick period,
--     2.5 flashes per second), reduced red <-> crimson (no white), off a
--     steady red accent (the carrier cue is essential gameplay feedback).
--   * Clock tint: the ice ramp on every enemy while prog.clock > 0; a
--     carrier keeps its red cue (it outranks the tint).
--   * Stun tint (G6, rules 3): the same ice ramp on a player tank while its
--     friendly-fire stun runs. It is steady in every flash mode: it is
--     essential gameplay feedback and has no flashing part.
--   * grenade flash: one field-wide dither of at most GRENADE_TICKS ticks
--     (full: 50 % white, fading to 25 % for the last half; reduced: 25 %
--     steel5, first half only; off: none).
--   * shovel warning (last `shovel_warning_ticks` of prog.shovel.left):
--     the enclosure blinks between its steel and brick looks (full: 12
--     ticks each way; reduced: 30 ticks each; off: no blink, the HUD bar
--     carries the warning).
--   * HUD bar flash in the warning window: orange/white (full, 8 ticks),
--     orange/red (reduced, 30 ticks), steady orange (off).

local M = {}

M.PULSE_TICKS = 12
M.SHIELD_TICKS = { full = 4, reduced = 12 }
M.CARRIER_HALF = 12
M.GRENADE_TICKS = 6
M.SHOVEL_BLINK = { full = 12, reduced = 30 }
M.BAR_BLINK = { full = 8, reduced = 30 }

-- Pulse frame (1 or 2) of the power-up icon.
function M.pulse_frame(tick, flash)
  if flash == "off" then
    return 1
  end
  return math.floor(tick / M.PULSE_TICKS) % 2 + 1
end

-- Shimmer frame (1..3) of the shield ring.
function M.shield_frame(tick, flash)
  local per = M.SHIELD_TICKS[flash]
  if not per then
    return 1
  end
  return math.floor(tick / per) % 3 + 1
end

-- The carrier ramp name (src/render/skin_flash.lua TINT_ORDER) at `tick`.
function M.carrier_ramp(tick, flash)
  if flash == "off" then
    return "red"
  end
  local second = math.floor(tick / M.CARRIER_HALF) % 2 == 1
  if not second then
    return "red"
  end
  return flash == "reduced" and "crimson" or "white"
end

-- The tint ramp of a view tank (layout.build entry) on `tick`, or nil:
-- enemies and stunned players only; a carrier flashes, else the Clock tints an
-- enemy; a stunned player (G6) gets the same ice ramp, steady.
function M.tank_ramp(t, tick, flash, clock)
  if t.kind == "player" then
    return (t.stun or 0) > 0 and "ice" or nil
  end
  if t.kind ~= "enemy" then
    return nil
  end
  if t.carrier then
    return M.carrier_ramp(tick, flash)
  end
  if clock > 0 then
    return "ice"
  end
  return nil
end

-- The light-source frame (config/lighting carrier frames, 1 or 2) of a
-- carrier ramp.
function M.carrier_light_frame(ramp)
  return ramp == "red" and 1 or 2
end

-- Grenade flash look at `left` ticks remaining (GRENADE_TICKS .. 1):
-- "half" (50 % white), "quarter" (25 % white), "dim" (25 % steel5) or nil.
function M.grenade_look(left, flash)
  if left <= 0 or flash == "off" then
    return nil
  end
  local early = left > M.GRENADE_TICKS / 2
  if flash == "reduced" then
    return early and "dim" or nil
  end
  return early and "half" or "quarter"
end

-- True while the shovel's warning window runs: 0 < left <= warn_ticks.
function M.shovel_warning_active(left, warn_ticks)
  return left > 0 and left <= warn_ticks
end

-- Writes the shovel-warning state of the terrain view into `out` and
-- returns it: { on = true while the BRICK look is shown, blocks = the
-- block states }, or nil when no warning draws (not in the window, or
-- flash off). `shovel` is prog.shovel (read only).
function M.shovel_warning(out, shovel, warn_ticks, tick, flash)
  local per = M.SHOVEL_BLINK[flash]
  if not per or not M.shovel_warning_active(shovel.left, warn_ticks) then
    return nil
  end
  out.on = math.floor(tick / per) % 2 == 1
  out.blocks = shovel.blocks
  return out
end

-- HUD effect bar: colour name of the shovel bar's fill at `tick`.
function M.shovel_bar_color(left, warn_ticks, tick, flash)
  if not M.shovel_warning_active(left, warn_ticks) then
    return "steel5"
  end
  local per = M.BAR_BLINK[flash]
  if not per then
    return "orange"
  end
  local second = math.floor(tick / per) % 2 == 1
  if not second then
    return "orange"
  end
  return flash == "reduced" and "red" or "white"
end

return M
