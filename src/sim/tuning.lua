-- Tuning tables: validation, plain value tables and the tuning id.
--
-- config/tuning.lua stores { value, provenance, note } entries. The
-- simulation reads a plain table of values ("values"), produced here.

local serialize = require("src.core.serialize")
local hash = require("src.core.hash")
local rules = require("src.sim.rules")

local M = {}

local PROVENANCE = { UNV = true, DOC = true }

-- Schema: every key the simulation reads, with its allowed range
-- ({ min, max }), list length ({ list, min, max }) or allowed values
-- ({ one_of = { ... } }).
M.SCHEMA = {
  player_speed = { min = 1, max = 64 },
  bullet_speed_normal = { min = 1, max = 512 },
  bullet_speed_fast = { min = 1, max = 512 },
  -- At most 64 u (G2 review P2-2): a footprint of size s centered within
  -- 32 u of a cell boundary then always lies inside the 2-cell (128 u)
  -- destruction strip centered on that boundary, since 32 + s / 2 <= 64.
  -- Larger bullets could touch brick outside their strip.
  bullet_size = { min = 8, max = 64 },
  bullet_limit = { list = 4, min = 1, max = 8 },
  fast_bullet_level = { min = 0, max = 3 },
  arena_player_level = { min = 0, max = 3 },
  turret_first_shot = { min = 1, max = 100000 },
  turret_period = { min = 1, max = 100000 },
  turret_bullet_speed = { min = 1, max = 512 },
  -- G2 terrain (G2 plan §9)
  brick_strip_cells = { one_of = { 2, 4 } },
  brick_strip_depth = { one_of = { 1, 2 } },
  steel_break_level = { min = 1, max = 3 },
  ice_slide_distance = { min = 0, max = 512 },
  -- G4 enemies, AI, spawner and outcome (G4_PLAN §15.1). Archetype lists
  -- are indexed in roster order: basic, fast, power, armor.
  enemy_speed = { list = 4, min = 1, max = 64 },
  enemy_hp = { list = 4, min = 1, max = 8 },
  enemy_fire_permille = { list = 4, min = 0, max = 1000 },
  ai_decision_period = { min = 1, max = 600 },
  ai_turn_min = { min = 1, max = 6000 },
  ai_turn_max = { min = 1, max = 6000 },
  ai_bias_target = { min = 0, max = 100 },
  -- at least 1: a block-triggered re-pick always has a direction left
  ai_bias_other = { min = 1, max = 100 },
  ai_player_focus = { min = 0, max = 1000 },
  spawn_marker_ticks = { min = 1, max = 600 },
  spawn_interval_base = { min = 1, max = 6000 },
  spawn_interval_step = { min = 0, max = 1000 },
  spawn_interval_min = { min = 1, max = 6000 },
  spawn_interval_2p_pct = { min = 1, max = 100 },
  max_enemies_1p = { min = 1, max = 8 },
  max_enemies_2p = { min = 1, max = 8 },
  stage_clear_delay = { min = 0, max = 6000 },
  player_respawn_delay = { min = 1, max = 6000 },
  -- G5 progression (G5_PLAN Appendix A). Read by rules 2 only: a rules-1
  -- world never reads them and tuning.id(values, version, 1) ignores them.
  start_lives = { min = 1, max = 9 },
  max_lives = { min = 1, max = 99 },
  spawn_shield_ticks = { min = 0, max = 6000 },
  score_kill = { list = 4, min = 0, max = 100000 },
  score_powerup = { min = 0, max = 100000 },
  extra_life_score = { min = 1, max = 1000000 },
  score_max = { min = 1, max = 999999 },
  helmet_ticks = { min = 1, max = 36000 },
  clock_ticks = { min = 1, max = 36000 },
  shovel_ticks = { min = 1, max = 36000 },
  shovel_warning_ticks = { min = 0, max = 36000 },
  -- G6 friendly-fire stun (G6_PLAN Appendix A). Read by rules 3 only.
  stun_ticks = { min = 1, max = 6000 },
}

-- The keys added by G5 (rules 2). Every other key of the schema is the
-- frozen G1-G4 key set, the only one rules 1 reads and hashes.
M.G5_KEYS = {
  start_lives = true,
  max_lives = true,
  spawn_shield_ticks = true,
  score_kill = true,
  score_powerup = true,
  extra_life_score = true,
  score_max = true,
  helmet_ticks = true,
  clock_ticks = true,
  shovel_ticks = true,
  shovel_warning_ticks = true,
}

-- The key added by G6 (rules 3). Rules 1 and rules 2 never read it, and
-- neither of their tuning ids contains it.
M.G6_KEYS = {
  stun_ticks = true,
}

-- Rules between keys: { key, other } means values[key] <= values[other].
M.ORDERED = {
  { "ai_turn_min", "ai_turn_max" },
  { "start_lives", "max_lives" },
  { "shovel_warning_ticks", "shovel_ticks" },
}

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

local function provenance_ok(tag)
  if type(tag) ~= "string" then
    return false
  end
  if PROVENANCE[tag] then
    return true
  end
  -- "TUNED (owner, YYYY-MM-DD)" / "MEASURED (method, source, date)"
  return tag:match("^TUNED %(.+, %d%d%d%d%-%d%d%-%d%d%)$") ~= nil
    or tag:match("^MEASURED %(.+, .+, %d%d%d%d%-%d%d%-%d%d%)$") ~= nil
end

-- Validates a values table against the schema. Returns true, or nil and a
-- list of problems.
function M.check_values(values)
  local problems = {}
  for key, rule in pairs(M.SCHEMA) do
    local v = values[key]
    if rule.list then
      if type(v) ~= "table" or #v ~= rule.list then
        problems[#problems + 1] = key .. ": expected a list of " .. rule.list .. " integers"
      else
        for i = 1, rule.list do
          if not is_int(v[i]) or v[i] < rule.min or v[i] > rule.max then
            problems[#problems + 1] = ("%s[%d]: integer in %d..%d expected"):format(
              key,
              i,
              rule.min,
              rule.max
            )
          end
        end
      end
    elseif rule.one_of then
      local ok = false
      for _, allowed in ipairs(rule.one_of) do
        ok = ok or v == allowed
      end
      if not ok then
        local names = {}
        for i, allowed in ipairs(rule.one_of) do
          names[i] = tostring(allowed)
        end
        problems[#problems + 1] = ("%s: one of %s expected, got %s"):format(
          key,
          table.concat(names, ", "),
          tostring(v)
        )
      end
    elseif not is_int(v) or v < rule.min or v > rule.max then
      problems[#problems + 1] = ("%s: integer in %d..%d expected, got %s"):format(
        key,
        rule.min,
        rule.max,
        tostring(v)
      )
    end
  end
  if #problems == 0 then
    for _, pair in ipairs(M.ORDERED) do
      if values[pair[1]] > values[pair[2]] then
        problems[#problems + 1] = ("%s: must be <= %s"):format(pair[1], pair[2])
      end
    end
  end
  for key in pairs(values) do
    if not M.SCHEMA[key] then
      problems[#problems + 1] = key .. ": unknown tuning key"
    end
  end
  table.sort(problems)
  if #problems > 0 then
    return nil, problems
  end
  return true
end

-- Validates a config/tuning.lua style table and returns its plain values.
function M.from_config(cfg)
  assert(type(cfg) == "table" and is_int(cfg.version), "tuning: version required")
  assert(type(cfg.entries) == "table", "tuning: entries required")
  local values, problems = {}, {}
  for key, e in pairs(cfg.entries) do
    if type(e) ~= "table" or e[1] == nil or not provenance_ok(e[2]) or type(e[3]) ~= "string" then
      problems[#problems + 1] = key .. ": entry must be { value, provenance, note }"
    else
      values[key] = e[1]
    end
  end
  local ok, value_problems = M.check_values(values)
  if not ok then
    for _, p in ipairs(value_problems) do
      problems[#problems + 1] = p
    end
  end
  if #problems > 0 then
    table.sort(problems)
    error("tuning: " .. table.concat(problems, "; "), 0)
  end
  return values
end

-- Deep copy of a values table (the F5 debug overlay edits a copy).
function M.copy(values)
  return serialize.decode(serialize.encode(values))
end

-- Tuning identity: hash of the canonical serialization of the version and
-- the values the rules profile reads (G5_PLAN §7.2). Equal tuning always
-- gives the same id.
--   rules 1 (the default): exactly the G1-G4 key set, the same canonical
--     bytes as before G5, so every legacy replay keeps its id; the G5 keys
--     cannot change it;
--   rules 2: every key except the G6 keys, so the G5 id is unchanged;
--   rules 3: all keys (G6_PLAN §6.2).
-- An unknown rules value is an error, never a default id.
function M.id(values, version, profile)
  assert(is_int(version), "tuning id: version required")
  local resolved, err = rules.resolve(profile)
  assert(resolved, "tuning id: " .. tostring(err))
  local hashed = values
  if resolved < 3 then
    hashed = {}
    for key, v in pairs(values) do
      if not M.G6_KEYS[key] and (resolved == 2 or not M.G5_KEYS[key]) then
        hashed[key] = v
      end
    end
  end
  return hash.string(serialize.encode({ version = version, values = hashed }))
end

-- The id an active tuning ({ values, version, id }) has under a profile: for
-- rules 1 the caller's `id` when present (unchanged G1-G4 behaviour),
-- otherwise computed from the values. Errors on an unknown profile.
function M.id_for(active, profile)
  local resolved, err = rules.resolve(profile)
  assert(resolved, "tuning id: " .. tostring(err))
  if resolved == 1 and active.id ~= nil then
    return active.id
  end
  return M.id(active.values, active.version, resolved)
end

-- The active tuning from config/tuning.lua: values, version and id.
function M.load()
  local cfg = require("config.tuning")
  local values = M.from_config(cfg)
  local ids = {}
  for _, r in ipairs(rules.SUPPORTED) do
    ids[r] = M.id(values, cfg.version, r)
  end
  -- `id` is the rules-1 id (the one every legacy replay and caller uses);
  -- `ids[rules]` is the id of each supported profile (1, 2, 3).
  return { values = values, version = cfg.version, id = ids[1], ids = ids }
end

return M
