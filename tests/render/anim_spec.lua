-- Track animation (G3 plan §7.3, §13.1-2): the track phase advances with
-- the forward distance a tank actually moved between sim ticks, holds when
-- the tank is blocked at contact and during an ice slide (skid cue), and
-- restarts cleanly on respawn. Scenarios drive the real simulation with
-- InputFrames; the animation reads the world after each sim.step, exactly
-- as src/app/states/arena.lua does.

local H = require("tests.sim.helpers")
local sim = require("src.sim.sim")
local serialize = require("src.core.serialize")
local anim = require("src.render.anim")
local boundaries = require("tools.lib.boundaries")
local fs = require("tools.lib.fs")

local F = H.frame
local SPEED = H.tuning().player_speed -- 7 u/tick, approved
local FRAMES = 3 -- track frames of the R1 tank sprites (assets/sprites/units.lua)

-- Expected frame after `travel` u of forward movement: one frame per
-- 256/24 u (one pixel at 24 px tiles).
local function frame_for(travel)
  return math.floor(travel * 24 / 256) % FRAMES + 1
end

-- Steps the sim n ticks with P1 input `p1` (and optional P2 input),
-- updating the animation after every tick. Returns per-tick records
-- { x, y, frame, slide } for P1.
local function drive(w, st, n, p1, p2)
  local out = {}
  local t = w.tanks[1]
  for _ = 1, n do
    H.run(w, 1, F(p1, p2))
    anim.update(st, w)
    out[#out + 1] = {
      x = t.x,
      y = t.y,
      frame = anim.track_frame(st, t.id, FRAMES),
      slide = t.slide_dir ~= nil,
    }
  end
  return out
end

local function start(w)
  local st = anim.new()
  anim.update(st, w)
  return st
end

local function open_world()
  return H.world({ arena = H.arena_data({}, H.entities({ 4, 20 }, { 20, 20 })) })
end

local function distinct(records)
  local seen, n = {}, 0
  for _, r in ipairs(records) do
    if not seen[r.frame] then
      seen[r.frame] = true
      n = n + 1
    end
  end
  return n
end

describe("render.anim (track animation)", function()
  it("is pure presentation code: no love, no requires, no clock", function()
    local src = assert(fs.read("src/render/anim.lua"))
    assert.are.same({}, boundaries.check_source("src/render/anim.lua", src))
    local code = boundaries.strip(src)
    assert.is_nil(code:find("require%s*%("))
    assert.is_nil(code:find("os%.%a"))
    assert.is_nil(code:find("math%.random"))
    assert.is_nil(code:gsub("ipairs", ""):find("pairs%s*%(")) -- ordered iteration only
  end)

  it("a tank driving forward cycles its track frames with the distance moved", function()
    local w = open_world()
    local st = start(w)
    local recs = drive(w, st, 60, "up")
    assert.are.equal(2560 - 60 * SPEED, w.tanks[1].y) -- it really drove
    for i, r in ipairs(recs) do
      assert.are.equal(frame_for(i * SPEED), r.frame, "tick " .. i)
    end
    assert.are.equal(FRAMES, distinct(recs))
    -- about one frame change per pixel: 420 u = 39 px -> 39 steps
    local changes = 0
    for i = 2, #recs do
      if recs[i].frame ~= recs[i - 1].frame then
        changes = changes + 1
      end
    end
    assert.is_true(changes >= 35 and changes <= 39, "changes " .. changes)
  end)

  it("a tank pushing into a wall does not animate its tracks", function()
    local w = open_world()
    H.fill(w, 0, 30, 51, 31, "steel") -- a steel band; P1's top is at 2560 u
    local st = start(w)
    local recs = drive(w, st, 120, "up")
    local p1 = w.tanks[1]
    assert.are.equal(32 * 64, p1.y) -- clamped to contact below the band
    local contact = math.ceil((2560 - 2048) / SPEED) -- 74: the tick it arrives
    local approach = {}
    for i = 1, contact do
      approach[i] = recs[i]
    end
    assert.are.equal(FRAMES, distinct(approach))
    for i = contact + 1, 120 do
      assert.are.same({ recs[contact].x, recs[contact].y }, { recs[i].x, recs[i].y })
      assert.are.equal(recs[contact].frame, recs[i].frame, "tick " .. i)
    end
  end)

  it("an ice slide holds the track frame while the position changes", function()
    local w = H.world({ arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 })) })
    H.fill(w, 10, 10, 41, 51, "ice")
    local st = start(w)
    local driving = drive(w, st, 30, "up")
    assert.are.equal(FRAMES, distinct(driving)) -- driving on ice animates
    local held = driving[#driving].frame
    local sliding = drive(w, st, 40, nil)
    local slide_ticks, moved = 0, 0
    local y = driving[#driving].y
    for _, r in ipairs(sliding) do
      if r.y ~= y then
        moved = moved + 1
        assert.are.equal(held, r.frame) -- the skid cue: position changes, frame holds
      end
      if r.slide then
        slide_ticks = slide_ticks + 1
      end
      y = r.y
    end
    assert.are.equal(28, moved) -- ice_slide_distance 192 = 27 x 7 + 3
    assert.is_true(slide_ticks >= 27)
    -- input again: the tracks move again
    local after = drive(w, st, 12, "left")
    assert.is_true(distinct(after) > 1)
  end)

  it("a respawned tank restarts its phase at its spawn, with no jump", function()
    local w = H.world({
      arena = H.arena_data({}, H.entities({ 4, 4 }, { 8, 4 }, { { "target", 24, 24 } })),
    })
    local st = start(w)
    local p1 = w.tanks[1]
    drive(w, st, 50, "down")
    assert.are.equal(frame_for(50 * SPEED), anim.track_frame(st, 1, FRAMES))
    H.add_bullet(w, 3, 512 - 32 - 5, p1.y + 88, "right", 17) -- the target's bullet
    local hit = drive(w, st, 1, nil)
    assert.is_false(p1.present)
    assert.is_nil(st.tanks[1]) -- an absent tank has no animation entry
    assert.are.equal(1, hit[1].frame)
    drive(w, st, 1, nil) -- respawn tick: 1600 u jump back to the spawn
    assert.is_true(p1.present)
    assert.are.same({ 512, 512 }, { p1.x, p1.y })
    assert.are.same({ x = 512, y = 512, travel = 0, sliding = false }, st.tanks[1])
    local recs = drive(w, st, 10, "down")
    for i, r in ipairs(recs) do
      assert.are.equal(frame_for(i * SPEED), r.frame)
    end
  end)

  it("phase depends only on the ticks and positions, not on draws or calls", function()
    local function run(reads_per_tick)
      local w = open_world()
      H.fill(w, 0, 30, 51, 31, "steel")
      local st = start(w)
      local frames = {}
      for tick = 1, 150 do
        local p1 = tick <= 90 and "up" or (tick <= 120 and "right" or "down")
        H.run(w, 1, F(p1, "left"))
        anim.update(st, w)
        for _ = 1, reads_per_tick do
          anim.track_frame(st, 1, FRAMES)
        end
        frames[tick] = anim.track_frame(st, 1, FRAMES) .. "/" .. anim.track_frame(st, 2, FRAMES)
      end
      return table.concat(frames, " "), serialize.encode(st), sim.hash(w)
    end
    local a1, s1, h1 = run(0)
    local a2, s2, h2 = run(7)
    assert.are.equal(a1, a2)
    assert.are.equal(s1, s2)
    assert.are.equal(h1, h2)
  end)

  it("ignores the perpendicular turn snap and long jumps", function()
    local t = { id = 1, present = true, x = 512, y = 1000, facing = "up" }
    local w = { tanks = { t } }
    local st = start(w)
    t.y, t.facing = 1024, "right" -- a blocked turn: snap only (not forward movement)
    anim.update(st, w)
    assert.are.equal(0, st.tanks[1].travel)
    t.x = 519 -- 7 u forward
    anim.update(st, w)
    assert.are.equal(7, st.tanks[1].travel)
    t.x = 519 + 1000 -- a teleport: the baseline moves, the phase does not
    anim.update(st, w)
    assert.are.same({ x = 1519, y = 1024, travel = 7, sliding = false }, st.tanks[1])
  end)

  it("treats single-frame sprites and unknown tanks as frame 1", function()
    local st = anim.new()
    assert.are.equal(1, anim.track_frame(st, 9, 3))
    assert.are.equal(1, anim.track_frame(nil, 1, 3))
    st.tanks[1] = { x = 0, y = 0, travel = 100, sliding = false }
    assert.are.equal(1, anim.track_frame(st, 1, 1))
  end)

  it("drops the entries of tanks that left the list and keeps the others (G4)", function()
    local function tank(id, x)
      return { id = id, x = x, y = 0, present = true, facing = "right" }
    end
    local st = anim.new()
    local w = { tanks = { tank(1, 0), tank(3, 0), tank(4, 0), tank(6, 0) } }
    anim.update(st, w)
    w.tanks = { tank(1, 6), tank(3, 6), tank(4, 6), tank(6, 6) }
    anim.update(st, w)
    assert.are.equal(6, st.tanks[4].travel)
    -- enemies 3 and 6 are destroyed and removed; 7 spawns
    w.tanks = { tank(1, 12), tank(4, 12), tank(7, 0) }
    anim.update(st, w)
    assert.is_nil(st.tanks[3])
    assert.is_nil(st.tanks[6])
    assert.are.equal(12, st.tanks[1].travel)
    assert.are.equal(12, st.tanks[4].travel)
    assert.are.equal(0, st.tanks[7].travel)
    assert.are.same({ 1, 4, 7 }, st.order)
    -- an empty list drops everything; the state stays bounded
    w.tanks = {}
    anim.update(st, w)
    assert.is_nil(next(st.tanks))
    assert.are.same({}, st.order)
  end)
end)
