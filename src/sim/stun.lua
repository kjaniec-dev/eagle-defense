-- The friendly-fire stun of rules 3 (G6_PLAN §5). Pure Lua; nothing here draws
-- from any RNG or reads input.
--
-- A friendly bullet (a player bullet reaching the OTHER player) marks the
-- victim `stun_pending` in the bullet phase. The mark becomes the stun in
-- phase 6.5, after the timers, so a stun always starts on the NEXT tick and is
-- symmetric (neither player's own actions of the hit tick depend on tank
-- order). A stun lasts exactly `stun_ticks` ticks: the stunned phases see
-- `stun` = D at tick T+1 … 1 at tick T+D.
--
-- Everything is reached through `rules.has_stun(w.rules)` guards in
-- src/sim/{sim,bullets,progress,world,replay}.lua; a rules-1 or rules-2
-- world never calls into this module and never hashes a stun field.
--
-- Tank fields (players only; defaults 0 / false / nil):
--   stun         ticks of stun left (0 = not stunned)
--   stun_pending a friendly hit landed this tick and is not applied yet
--   stun_by      tank id of the shooter of the FIRST effective friendly
--                impact of the tick (attribution, G6 C4); never hashed

local M = {}

-- Phase 5 (bullets.hit_tank): the friendly hit of bullet `b` on the present,
-- unshielded player `t` is effective. The first effective impact of a tick
-- attributes the stun; later ones in the same tick only keep it pending.
function M.friendly_hit(_, t, b)
  if not t.stun_pending then
    t.stun_pending = true
    t.stun_by = b.owner
  end
end

-- A player tank loses its stun entirely (a life lost, 6.3).
function M.clear(t)
  t.stun, t.stun_pending, t.stun_by = 0, false, nil
end

-- 6.4: the countdown, in tank (slot) order; reaching 0 is a natural expiry.
function M.countdown(w, emit)
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.stun > 0 then
      t.stun = t.stun - 1
      if t.stun == 0 then
        emit(w, { type = "effect_expired", effect = "stun", slot = t.slot })
      end
    end
  end
end

-- The slot of the player tank with id `id` (a player's id is its slot in a
-- progression world; looked up rather than assumed).
local function slot_of(w, id)
  for _, t in ipairs(w.tanks) do
    if t.id == id and t.kind == "player" then
      return t.slot
    end
  end
  return nil
end

-- 6.5: pending stuns become stuns, in slot order. A full refresh, never a
-- stack: `stun` is set to stun_ticks whatever it was. The slide of an ice
-- tank is cancelled. `refreshed` is true when the player was already stunned
-- (a refresh in the last stunned tick, after 6.4 emitted `effect_expired`, has
-- stun = 0 here and reports false while the world never shows a gap).
function M.apply(w, emit, clear_ice)
  local ticks = w.tuning.stun_ticks
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.stun_pending then
      local refreshed = t.stun > 0
      t.stun = ticks
      t.stun_pending = false
      clear_ice(t)
      emit(w, {
        type = "player_stunned",
        tank = t.id,
        slot = t.slot,
        by = t.stun_by,
        by_slot = slot_of(w, t.stun_by),
        ticks = ticks,
        refreshed = refreshed,
        x = t.x,
        y = t.y,
      })
      t.stun_by = nil
    end
  end
end

-- Invariant 14a, every tick (rules 3: the bounds; every other profile: no stun
-- state at all). Appends messages to `out`.
function M.violations(w, out)
  local has = w.rules >= 3
  local limit = has and w.tuning.stun_ticks or 0
  local progress_players = w.prog and w.prog.players
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" then
      local tag = ("player %d"):format(t.slot)
      if t.stun < 0 or t.stun > limit then
        out[#out + 1] = ("%s: stun %d outside 0..%d"):format(tag, t.stun, limit)
      end
      if t.stun_pending then
        out[#out + 1] = tag .. ": stun_pending left over after the tick"
      end
      if t.stun > 0 then
        if not t.present then
          out[#out + 1] = tag .. ": stunned but not present"
        end
        local p = progress_players and progress_players[t.slot]
        if p and p.out then
          out[#out + 1] = tag .. ": stunned but out"
        end
      end
    end
  end
end

-- Invariant 14b: the state of every stunned tank at the start of a tick.
function M.snapshot(w)
  local list
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" and t.stun > 0 then
      list = list or {}
      list[#list + 1] = { id = t.id, slot = t.slot, x = t.x, y = t.y, facing = t.facing }
    end
  end
  return list
end

-- Invariant 14b across one tick: a tank stunned at its start ends it with the
-- same position and facing and fired nothing, unless it was destroyed in that
-- tick (`player_life_lost`). `before` is M.snapshot at the start of the tick.
function M.hold_violations(w, before, tick_events)
  local out = {}
  if not before then
    return out
  end
  local lost, shot = {}, {}
  for _, e in ipairs(tick_events) do
    if e.type == "player_life_lost" then
      lost[e.slot] = true
    elseif e.type == "shot" then
      shot[e.tank] = true
    end
  end
  for _, b in ipairs(before) do
    if not lost[b.slot] then
      for _, t in ipairs(w.tanks) do
        if t.id == b.id and t.kind == "player" then
          if t.x ~= b.x or t.y ~= b.y or t.facing ~= b.facing then
            out[#out + 1] = ("player %d: moved or turned while stunned (%d,%d %s -> %d,%d %s)"):format(
              b.slot,
              b.x,
              b.y,
              b.facing,
              t.x,
              t.y,
              t.facing
            )
          end
          if shot[t.id] then
            out[#out + 1] = ("player %d: fired while stunned"):format(b.slot)
          end
        end
      end
    end
  end
  return out
end

return M
