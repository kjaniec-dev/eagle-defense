local cues = require("src.audio.cues")
local S = require("tests.sim.stage_helpers")
local H = S.H
local powerups = require("src.sim.powerups")

local function scenario(w, step)
  local state, log = cues.new(w), {}
  local function advance(n, input)
    for _ = 1, n do
      local requests = cues.map(state, step(w, 1, H.frame(input)), w)
      for _, r in ipairs(requests) do
        log[#log + 1] = r
      end
    end
  end
  return advance, log
end

local function find(log, cue)
  local found = {}
  for _, request in ipairs(log) do
    if request.cue == cue then
      found[#found + 1] = request
    end
  end
  return found
end

describe("SFX from real InputFrame scenarios", function()
  it("fires a shell and hears its brick removal with no paired impact", function()
    local rows = S.map()
    S.put(rows, 23, 8, "BB")
    local w = S.world({ rows = rows, spawner = false })
    local advance, log = scenario(w, S.run)
    advance(1, { dir = "up", press = true })
    advance(35)
    assert.are.equal(1, #find(log, "shot_player"))
    assert.are.equal(1, #find(log, "brick_break"))
    assert.is_true(find(log, "brick_break")[1].tick > log[1].tick)
    assert.are.equal(0, #find(log, "hit_brick"))
  end)

  it("a hostile hit removes a life and requests one player death", function()
    local w = S.world({ rules = 3, spawner = false })
    local p1 = S.player(w, 1)
    p1.shield = 0
    local enemy = S.enemy(w, "basic", 1500, 128, { hold = true })
    S.shoot_player(w, enemy, p1)
    local advance, log = scenario(w, S.run)
    local lives = w.prog.players[1].lives
    advance(1)
    assert.is_false(p1.present)
    assert.are.equal(lives - 1, w.prog.players[1].lives)
    assert.are.equal(1, #find(log, "player_destroyed"))
  end)

  it("a real grenade pickup removes three enemies with one boosted blast", function()
    local w = S.world({ rules = 3, spawner = false })
    local p1 = S.player(w, 1)
    for i = 1, 3 do
      S.enemy(w, "basic", i * 512, 512, { hold = true })
    end
    powerups.place(w, "grenade", p1.x, p1.y)
    local advance, log = scenario(w, S.run)
    advance(1)
    assert.are.equal(1, #w.tanks)
    assert.are.equal(1, #find(log, "pickup_generic"))
    assert.are.equal(1, #find(log, "grenade_blast"))
    assert.near(2.37744, find(log, "grenade_blast")[1].gain_db, 0.00001)
  end)

  it("sounds the Shovel collection, warning and natural expiry in order", function()
    local w = S.world({ rules = 3, spawner = false })
    local p1 = S.player(w, 1)
    powerups.place(w, "shovel", p1.x, p1.y)
    local advance, log = scenario(w, S.run)
    advance(w.tuning.shovel_ticks + 2)
    local pickup, warning, finish =
      find(log, "pickup_shovel"), find(log, "shovel_warning"), find(log, "shovel_end")
    assert.are.equal(1, #pickup)
    assert.are.equal(1, #warning)
    assert.are.equal(1, #finish)
    assert.is_true(pickup[1].tick < warning[1].tick and warning[1].tick < finish[1].tick)
    assert.are.equal(0, w.prog.shovel.left)
  end)

  it("a fired friendly shell stuns and reboots the victim exactly 180 ticks later", function()
    local w = S.world({ players = 2, rules = 3, spawner = false })
    local p1, p2 = S.player(w, 1), S.player(w, 2)
    p1.x, p1.y, p1.facing = 512, 1024, "right"
    p2.x, p2.y, p2.shield = 1024, 1024, 0
    local advance, log = scenario(w, S.run)
    advance(1, { dir = "right", press = true })
    advance(205)
    local hit, release = find(log, "player_stunned"), find(log, "stun_end")
    assert.are.equal(1, #hit)
    assert.are.equal(1, #release)
    assert.are.equal(180, release[1].tick - hit[1].tick)
    assert.are.equal(0, p2.stun)
  end)

  it("a real slide emits one skid and the tank continues to move", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    H.fill(w, 10, 10, 41, 51, "ice")
    local advance, log = scenario(w, H.run)
    advance(30, "up")
    local before = w.tanks[1].y
    advance(40)
    local skids = find(log, "ice_skid")
    assert.are.equal(1, #skids)
    assert.are.equal(31, skids[1].tick)
    assert.are.equal(before - w.tuning.ice_slide_distance, w.tanks[1].y)
  end)
end)
