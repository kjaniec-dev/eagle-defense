-- Campaign entry state (G5_PLAN §4.2, §6.1, §7.1): validation of the `carry`
-- and `item_kinds` a rules-2 stage world or stage replay starts from. Pure.
-- G5 WP5 extends this module with the session, stage seeds and
-- finish_stage / next_stage; WP1 provides the header validation only.
--
--   carry = { [slot] = { lives, score, level, kills = {4}, pickups } }
--     keys exactly the participating slots ({1} in 1P, {1, 2} in 2P)

local powerups = require("src.sim.powerups")

local M = {}

local FIELDS = { lives = true, score = true, level = true, kills = true, pickups = true }

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

local function in_range(v, lo, hi)
  return is_int(v) and v >= lo and v <= hi
end

local function plain_list(v, n)
  if type(v) ~= "table" then
    return false
  end
  local count = 0
  for k in pairs(v) do
    if not is_int(k) or k < 1 then
      return false
    end
    count = count + 1
  end
  return count == #v and (n == nil or count == n)
end

-- Validates a carry for `players` participating slots against the tuning
-- values (max_lives, score_max). Returns true, or nil and a message.
function M.check_carry(carry, players, values)
  if type(carry) ~= "table" then
    return nil, "carry: table expected"
  end
  for k in pairs(carry) do
    if not (k == 1 or k == 2) or k > players then
      return nil, ("carry: slot %s does not participate (%dP)"):format(tostring(k), players)
    end
  end
  local alive = false
  for slot = 1, players do
    local c = carry[slot]
    if type(c) ~= "table" then
      return nil,
        ("carry: slot %d missing (keys must be exactly the participating slots)"):format(slot)
    end
    for k in pairs(c) do
      if not FIELDS[k] then
        return nil, ("carry[%d]: unknown field %s"):format(slot, tostring(k))
      end
    end
    if not in_range(c.lives, 0, values.max_lives) then
      return nil, ("carry[%d]: lives must be an integer 0..%d"):format(slot, values.max_lives)
    end
    if not in_range(c.score, 0, values.score_max) then
      return nil, ("carry[%d]: score must be an integer 0..%d"):format(slot, values.score_max)
    end
    if not in_range(c.level, 0, 3) then
      return nil, ("carry[%d]: level must be an integer 0..3"):format(slot)
    end
    if c.lives == 0 and c.level ~= 0 then
      return nil, ("carry[%d]: level must be 0 when lives is 0"):format(slot)
    end
    if not plain_list(c.kills, 4) then
      return nil, ("carry[%d]: kills must be a list of four integers"):format(slot)
    end
    for i = 1, 4 do
      if not in_range(c.kills[i], 0, values.score_max) then
        return nil,
          ("carry[%d]: kills[%d] must be an integer 0..%d"):format(slot, i, values.score_max)
      end
    end
    if not in_range(c.pickups, 0, values.score_max) then
      return nil, ("carry[%d]: pickups must be an integer 0..%d"):format(slot, values.score_max)
    end
    alive = alive or c.lives >= 1
  end
  if not alive then
    return nil, "carry: at least one participating slot needs lives >= 1"
  end
  return true
end

-- Validates the forced drop kinds: up to powerups.MAX_FORCED of the six
-- kind names. Returns true, or nil and a message.
function M.check_item_kinds(kinds)
  if not plain_list(kinds) then
    return nil, "item_kinds: list expected"
  end
  if #kinds > powerups.MAX_FORCED then
    return nil, ("item_kinds: at most %d kinds"):format(powerups.MAX_FORCED)
  end
  for i, k in ipairs(kinds) do
    if type(k) ~= "string" or not powerups.INDEX[k] then
      return nil, ("item_kinds[%d]: unknown power-up kind %s"):format(i, tostring(k))
    end
  end
  return true
end

return M
