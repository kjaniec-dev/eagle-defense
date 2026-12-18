local bit = require("bit")
local config = require("config.audio")
local units = require("src.sim.units")

local M = {}
local log2 = math.log(2)

local function snapshot(world)
  local tanks = {}
  for _, t in ipairs(world.tanks) do
    tanks[t.id] = {
      x = t.x,
      y = t.y,
      level = t.level,
      carrier = t.carrier,
      archetype = t.archetype,
      slide_dir = t.slide_dir,
      present = t.present,
    }
  end
  return tanks
end

function M.new(world)
  return { cooldowns = {}, tanks = world and snapshot(world) or {}, last_tick = nil }
end

function M.pan(x)
  if not x then
    return 0
  end
  return math.max(-1, math.min(1, x * 2 / units.FIELD - 1)) * config.pan_width
end

-- 16777619 = 2^24 + 403. Split the multiply to keep both terms exact.
local function variant(tick, id, def)
  local hash = 2166136261
  for _, value in ipairs({ tick, id, def.index }) do
    for _ = 1, 4 do
      hash = bit.bxor(hash, bit.band(value, 255))
      hash = bit.tobit(hash * 403 + bit.lshift(hash, 24))
      value = bit.rshift(value, 8)
    end
  end
  return 1 + (hash % 4294967296) % def.variants
end

local pickup = {
  star = "pickup_star",
  grenade = "pickup_generic",
  tank = "pickup_generic",
  helmet = "pickup_helmet",
  clock = "pickup_clock",
  shovel = "pickup_shovel",
}
local expires =
  { clock = "clock_end", shield = "shield_end", shovel = "shovel_end", stun = "stun_end" }
local direct = {
  bullet_cancel = "bullet_cancel",
  hq_destroyed = "hq_destroyed",
  tank_respawn = "player_respawn",
  enemy_spawn_marker = "spawn_marker",
  powerup_spawned = "powerup_spawned",
  powerup_removed = "powerup_removed",
  player_eliminated = "player_eliminated",
  shovel_warning = "shovel_warning",
  player_stunned = "player_stunned",
}

local function break_x(e)
  local total = 0
  for _, index in ipairs(e.cells) do
    total = total + ((index - 1) % units.CELLS + 0.5) * units.CELL
  end
  return #e.cells > 0 and total / #e.cells or nil
end

local function classify(e, tanks, previous, context, tuning)
  if e.type == "shot" then
    local source = tanks[e.tank] or previous[e.tank]
    if e.tank <= 2 then
      local before = previous[e.tank]
      local level = context.upgrades[e.tank]
        or (before and before.level)
        or (source and source.level)
        or 0
      local fast = level >= tuning.fast_bullet_level
      return fast and "shot_player_fast" or "shot_player", e.tank
    end
    return source and source.archetype == "power" and "shot_enemy_power" or "shot_enemy", e.tank
  elseif e.type == "bullet_hit_solid" then
    if not context.breaks[e.bullet] then
      return e.terrain == "steel" and "hit_steel"
        or e.terrain == "brick" and "hit_brick"
        or "hit_bound"
    end
  elseif e.type == "terrain_destroyed" then
    local x = break_x(e)
    return e.terrain == "steel" and "steel_break" or "brick_break",
      x and x >= units.FIELD / 2 and 2 or 1,
      x
  elseif e.type == "tank_hit" then
    if e.shielded then
      return "shield_deflect"
    elseif e.archetype then
      return e.hp_left > 0 and "hit_armor" or nil
    elseif not e.friendly and e.tank <= 2 then
      return "player_destroyed", e.tank
    end
  elseif e.type == "tank_destroyed" then
    if e.cause == "grenade" then
      return "grenade_blast", 0
    end
    return (e.archetype == "power" or e.archetype == "armor") and "explode_heavy" or "explode_small"
  elseif e.type == "bullet_hit_hq" then
    return not e.destroyed and "hq_hit" or nil
  elseif e.type == "tank_spawn" then
    local tank = tanks[e.tank]
    return tank and tank.carrier and "carrier_spawn" or nil
  elseif e.type == "powerup_taken" then
    return not (e.kind == "star" and context.upgrades[e.slot]) and pickup[e.kind] or nil
  elseif e.type == "player_upgraded" then
    return e.changed and "player_upgraded" or nil, nil, context.star_x[e.slot]
  elseif e.type == "extra_life" then
    return e.granted and "extra_life" or nil
  elseif e.type == "effect_expired" then
    return (e.effect ~= "shield" or e.slot) and expires[e.effect] or nil
  end
  return direct[e.type]
end

local function before(a, b)
  if a.priority ~= b.priority then
    return a.priority > b.priority
  elseif a.cue ~= b.cue then
    return a.cue < b.cue
  elseif a.pan ~= b.pan then
    return a.pan < b.pan
  elseif a.key ~= b.key then
    return a.key < b.key
  end
  return a.order < b.order
end

function M.map(state, events, world, frozen)
  local candidates, loops = {}, {}
  local tick = world.tick
  if state.last_tick == tick then
    return candidates, loops
  end
  state.last_tick = tick
  local context = { breaks = {}, upgrades = {}, star_x = {} }
  for _, e in ipairs(events) do
    if e.type == "terrain_destroyed" then
      context.breaks[e.bullet] = true
    elseif e.type == "powerup_taken" and e.kind == "star" then
      context.star_x[e.slot] = e.x
    elseif e.type == "player_upgraded" and e.changed then
      context.upgrades[e.slot] = e.level or 0
    end
  end
  local tanks = snapshot(world)

  local coalesced = {}
  local function add(cue, primary, key, x, refreshed)
    local def = config.cues[cue]
    local pan = M.pan(x)
    local group_key = key and cue .. ":" .. key
    local existing = group_key and coalesced[group_key]
    if existing then
      existing.count = existing.count + 1
      existing.sum = existing.sum + pan
      existing.pan = existing.sum / existing.count
      existing.gain_db = def.gain_db + math.min(3, 1.5 * math.log(existing.count) / log2)
      return
    end
    local request = {
      cue = cue,
      variant = cue == "player_stunned" and (refreshed and 2 or 1) or variant(tick, primary, def),
      priority = def.priority,
      group = def.group,
      pan = pan,
      gain_db = def.gain_db,
      key = key or primary,
      tick = tick,
      count = 1,
      sum = pan,
      order = #candidates + 1,
    }
    candidates[#candidates + 1] = request
    if group_key then
      coalesced[group_key] = request
    end
  end

  for _, e in ipairs(events) do
    local cue, key, x = classify(e, tanks, state.tanks, context, world.tuning)
    if cue then
      x = x or e.x
      local offset = e.type == "player_upgraded" and units.TILE / 2 or config.offsets[e.type] or 0
      local primary = e.bullet or e.tank or e.id or e.a or e.slot or e.roster or e.point or 0
      add(cue, primary, key, x and x + offset, e.type == "player_stunned" and e.refreshed)
    end
  end
  for slot = 1, 2 do
    local tank, previous = tanks[slot], state.tanks[slot]
    if tank and tank.present and not frozen then
      local x = tank.x + units.TANK / 2
      local continuing = previous and previous.present
      loops[slot] = {
        pan = M.pan(x),
        moving = continuing and (tank.x ~= previous.x or tank.y ~= previous.y) or false,
      }
      if tank.slide_dir and (not continuing or not previous.slide_dir) then
        add("ice_skid", slot, slot, x)
      end
    end
  end
  state.tanks = tanks
  table.sort(candidates, before)
  local requests, bursts = {}, {}
  for _, r in ipairs(candidates) do
    local def = config.cues[r.cue]
    local burst = def.burst
    local count = bursts[burst] or 0
    local cooldown = r.cue
    if burst == "enemy_shot" or r.cue == "ice_skid" then
      cooldown = (burst or r.cue) .. ":" .. r.key
    end
    local next_tick = state.cooldowns[cooldown] or 0
    if tick >= next_tick and (not burst or count < config.tick_caps[burst]) then
      requests[#requests + 1] = r
      if burst then
        bursts[burst] = count + 1
      end
      if def.cooldown then
        state.cooldowns[cooldown] = tick + def.cooldown
      end
    end
  end
  -- Enemy identifiers grow through a stage. Expire old shooter cooldown entries.
  for key, until_tick in pairs(state.cooldowns) do
    if until_tick <= tick then
      state.cooldowns[key] = nil
    end
  end
  return requests, loops
end

return M
