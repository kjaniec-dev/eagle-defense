local cues = require("src.audio.cues")
local units = require("src.sim.units")

local function world(tick)
  return {
    tick = tick or 1,
    tuning = { fast_bullet_level = 1 },
    tanks = {
      { id = 1, level = 0, present = true, x = 0, y = 0 },
      { id = 2, level = 2, present = true, x = 0, y = 0 },
      { id = 3, archetype = "basic", present = true, x = 0, y = 0 },
      { id = 4, archetype = "power", present = true, carrier = true, x = 0, y = 0 },
    },
  }
end

local function event(kind, fields)
  fields = fields or {}
  if kind == "terrain_destroyed" then
    fields.bullet = fields.bullet or 1
  end
  fields.type = kind
  return fields
end

describe("audio event mapping", function()
  local mapped = {
    { "shot_player", "shot", { tank = 1, bullet = 3 } },
    { "shot_player_fast", "shot", { tank = 2, bullet = 3 } },
    { "shot_enemy", "shot", { tank = 3, bullet = 3 } },
    { "shot_enemy_power", "shot", { tank = 4, bullet = 3 } },
    { "bullet_cancel", "bullet_cancel", { a = 1, b = 2 } },
    { "hit_bound", "bullet_hit_solid", { kind = "bound" } },
    { "hit_bound", "bullet_hit_solid", { terrain = "block" } },
    { "hit_steel", "bullet_hit_solid", { terrain = "steel" } },
    { "hit_brick", "bullet_hit_solid", { terrain = "brick" } },
    { "brick_break", "terrain_destroyed", { terrain = "brick", cells = { 1, 2 } } },
    { "steel_break", "terrain_destroyed", { terrain = "steel", cells = { 1, 2 } } },
    { "hit_armor", "tank_hit", { tank = 3, archetype = "armor", hp_left = 1 } },
    { "shield_deflect", "tank_hit", { tank = 1, shielded = true } },
    { "explode_small", "tank_destroyed", { tank = 3, archetype = "basic" } },
    { "explode_small", "tank_destroyed", { tank = 3, archetype = "fast" } },
    { "explode_heavy", "tank_destroyed", { tank = 4, archetype = "power" } },
    { "explode_heavy", "tank_destroyed", { tank = 4, archetype = "armor" } },
    { "grenade_blast", "tank_destroyed", { tank = 3, cause = "grenade" } },
    { "player_destroyed", "tank_hit", { tank = 1, friendly = false } },
    { "hq_hit", "bullet_hit_hq", { destroyed = false } },
    { "hq_destroyed", "hq_destroyed" },
    { "spawn_marker", "enemy_spawn_marker" },
    { "carrier_spawn", "tank_spawn", { tank = 4 } },
    { "player_respawn", "tank_respawn" },
    { "powerup_spawned", "powerup_spawned" },
    { "powerup_removed", "powerup_removed" },
    { "pickup_generic", "powerup_taken", { kind = "grenade" } },
    { "pickup_generic", "powerup_taken", { kind = "tank" } },
    { "pickup_star", "powerup_taken", { kind = "star", slot = 1 } },
    { "pickup_helmet", "powerup_taken", { kind = "helmet" } },
    { "pickup_clock", "powerup_taken", { kind = "clock" } },
    { "pickup_shovel", "powerup_taken", { kind = "shovel" } },
    { "player_upgraded", "player_upgraded", { changed = true, slot = 1 } },
    { "extra_life", "extra_life", { granted = true } },
    { "clock_end", "effect_expired", { effect = "clock" } },
    { "shield_end", "effect_expired", { effect = "shield", slot = 1 } },
    { "shovel_warning", "shovel_warning" },
    { "shovel_end", "effect_expired", { effect = "shovel" } },
    { "player_stunned", "player_stunned", { tank = 2, refreshed = true }, 2 },
    { "player_stunned", "player_stunned", { tank = 2, refreshed = false }, 1 },
    { "stun_end", "effect_expired", { effect = "stun" } },
    { "player_eliminated", "player_eliminated" },
  }
  for _, row in ipairs(mapped) do
    it(row[2] .. " requests " .. row[1], function()
      local events = { event(row[2], row[3]) }
      local requests = cues.map(cues.new(), events, world())
      assert.are.equal(1, #requests)
      assert.are.equal(row[1], requests[1].cue)
      if row[4] then
        assert.are.equal(row[4], requests[1].variant)
      end
    end)
  end

  it("keeps unmapped events and no-op conditions silent", function()
    local requests = cues.map(cues.new(), {
      event("score"),
      event("respawn_blocked"),
      event("spawn_blocked"),
      event("powerup_failed"),
      event("terrain_changed"),
      event("player_life_lost"),
      event("tank_spawn", { tank = 3 }),
      event("stage_clear"),
      event("game_over"),
      event("tank_hit", { tank = 1, friendly = true }),
      event("tank_hit", { tank = 3, archetype = "armor", hp_left = 0 }),
      event("bullet_hit_hq", { destroyed = true }),
      event("player_upgraded", { slot = 2, changed = false }),
      event("extra_life", { granted = false }),
      event("effect_expired", { effect = "shield" }),
    }, world())
    assert.are.same({}, requests)
  end)

  it("suppresses partners even when the primary event arrives later", function()
    local requests = cues.map(cues.new(), {
      event("bullet_hit_solid", { bullet = 20, terrain = "steel" }),
      event("powerup_taken", { slot = 1, kind = "star", x = 0 }),
      event("player_life_lost", { tank = 1 }),
      event("tank_hit", { tank = 1 }),
      event("player_upgraded", { slot = 1, changed = true, level = 1 }),
      event("terrain_destroyed", { bullet = 20, terrain = "steel", cells = { 52 } }),
      event("powerup_taken", { slot = 2, kind = "star", x = 0 }),
      event("player_upgraded", { slot = 2, changed = false }),
    }, world())
    local ids = {}
    for _, request in ipairs(requests) do
      ids[#ids + 1] = request.cue
    end
    assert.are.same({ "player_destroyed", "pickup_star", "player_upgraded", "steel_break" }, ids)
    assert.are.equal(cues.pan(128), requests[3].pan)
  end)

  it("centres box positions and derives break positions from cells", function()
    local field = units.FIELD
    assert.are.equal(-0.5, cues.pan(-10))
    assert.are.equal(0.5, cues.pan(field + 10))
    assert.are.equal(0, cues.pan(nil))
    for _, kind in ipairs({
      "tank_destroyed",
      "tank_respawn",
      "enemy_spawn_marker",
      "tank_spawn",
      "hq_destroyed",
      "powerup_taken",
      "powerup_spawned",
      "player_stunned",
    }) do
      local requests = cues.map(cues.new(), {
        event(kind, { tank = 4, x = field / 2 - 128, kind = "clock" }),
      }, world())
      assert.are.equal(0, requests[1].pan, kind)
    end
    local requests = cues.map(cues.new(), {
      event("shot", { tank = 1, x = field / 2, tank_x = 0 }),
      event("tank_hit", { tank = 1, x = field }),
      event("terrain_destroyed", { terrain = "brick", cells = { 1, 2 } }),
    }, world())
    assert.are.equal(0.5, requests[1].pan)
    assert.are.equal(cues.pan(64), requests[2].pan)
    assert.are.equal(0, requests[3].pan)
  end)

  it("merges grenades across a tick and starts at most three impacts and explosions", function()
    local state, w = cues.new(), world()
    local events = { event("powerup_taken", { kind = "grenade" }) }
    for i = 1, 4 do
      events[#events + 1] =
        event("tank_destroyed", { tank = i + 2, cause = "grenade", x = i * 256 })
      events[#events + 1] =
        event("tank_destroyed", { tank = i + 10, archetype = "armor", x = i * 256 })
      events[#events + 1] = event("tank_hit", { tank = 10 + i, archetype = "armor", hp_left = 1 })
    end
    local requests = cues.map(state, events, w)
    local impacts, explosions = 0, 0
    for _, r in ipairs(requests) do
      if r.group == "explosion" then
        explosions = explosions + 1
      elseif r.group == "impact" then
        impacts = impacts + 1
      end
    end
    assert.are.same({ 3, 3 }, { impacts, explosions })
    -- Three grenade victims produce an audible but bounded boost.
    w.tick = 2
    requests = cues.map(state, { events[1], events[2], events[5], events[8] }, w)
    assert.are.equal("grenade_blast", requests[1].cue)
    assert.near(2.37744, requests[1].gain_db, 0.00001)
    assert.near(cues.pan(512 + 128), requests[1].pan, 0.00001)
    assert.are.equal("pickup_generic", requests[2].cue)
    assert.are.same({}, cues.map(state, events, w))
  end)

  it("caps shots, coalesces a shooter and honours each shooter's cooldown", function()
    local state, w = cues.new(), world()
    local shooting = {
      event("shot", { tank = 3, bullet = 9, x = 100 }),
      event("shot", { tank = 3, bullet = 11, x = 300 }),
      event("shot", { tank = 4, bullet = 12 }),
      event("shot", { tank = 5, bullet = 13, x = units.FIELD }),
    }
    local requests = cues.map(state, shooting, w)
    assert.are.equal(2, #requests)
    assert.are.equal(-5.5, requests[1].gain_db)
    assert.are.equal(cues.pan(200), requests[1].pan)
    w.tick = 2
    assert.are.equal(1, #cues.map(state, shooting, w))
    w.tick = 4
    assert.are.equal(2, #cues.map(state, shooting, w))
  end)

  it("suppresses repeated clacks until the precise cooldown boundary", function()
    local state, w = cues.new(), world()
    local hit = event("bullet_hit_solid", { kind = "bound" })
    for tick = 1, 9 do
      w.tick = tick
      assert.are.equal(tick % 4 == 1 and 1 or 0, #cues.map(state, { hit }, w))
    end
  end)

  it("retains upgraded weapon sound on the fire-and-die tick", function()
    local w = world()
    local state = cues.new(w)
    w.tanks[2].level, w.tanks[2].present = 0, false
    local requests = cues.map(state, { event("shot", { tank = 2, bullet = 7 }) }, w)
    assert.are.equal("shot_player_fast", requests[1].cue)
  end)

  it("uses the prescribed FNV-1a variant and stable priority/cue order", function()
    local w = world(123)
    local events = {
      event("shot", { tank = 1, bullet = 77 }),
      event("shot", { tank = 2, bullet = 78 }),
      event("hq_destroyed"),
    }
    local first = cues.map(cues.new(), events, w)
    local second = cues.map(cues.new(), events, w)
    assert.are.same(first, second)
    assert.are.equal("hq_destroyed", first[1].cue)
    assert.are.equal("shot_player", first[2].cue)
    assert.are.equal(1, first[2].variant)
    assert.are.equal("shot_player_fast", first[3].cue)
  end)
end)
