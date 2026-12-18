local P = require("tests.app.product_helpers")
local mapper = require("src.input.mapper")
local sim = require("src.sim.sim")
local recorder = require("src.app.session_recorder")
local stages = require("tests.sim.stage_helpers")

describe("G8 pause and neutral-first ownership", function()
  local original
  before_each(function()
    original = _G.love
  end)
  after_each(function()
    _G.love = original
  end)

  it("pauses before the tick and resumes to the same hash and F8 checkpoint sequence", function()
    local reference = P.new()
    reference:start(2)
    local paused = P.new()
    paused:start(2)
    local function prepare(x)
      local player = stages.player(x.arena.world, 2)
      player.stun = 80
      stages.player_bullet(x.arena.world, 1, 800, 900, "up", 17)
      for _ = 1, x.arena.recording.every - 1 do
        x:tick(mapper.empty_frame())
      end
      player.stun = 80
      stages.player_bullet(x.arena.world, 1, 800, 900, "up", 17)
    end
    prepare(reference)
    prepare(paused)

    local before = sim.hash(paused.arena.world)
    local tick = paused.arena.recording.ticks
    local frame = mapper.empty_frame()
    frame[2].pause_pressed = true
    paused:tick(frame)
    assert.are.equal("pause", paused.menu:model().id)
    assert.are.equal(before, sim.hash(paused.arena.world))
    assert.are.equal(tick, paused.arena.recording.ticks)
    local events = #paused.audio_events
    for _ = 1, 60 do
      paused:tick()
    end
    assert.are.equal(events, #paused.audio_events)
    assert.are.equal(before, sim.hash(paused.arena.world))
    paused:button("Resume")
    frame[2].pause_pressed = false
    paused:tick(frame)
    reference:tick(frame)
    assert.are.equal(sim.hash(reference.arena.world), sim.hash(paused.arena.world))
    assert.are.same(recorder.full(reference.arena.recording), recorder.full(paused.arena.recording))
  end)

  it("requires explicit Resume after focus returns and consumes a held pad's fire", function()
    local pad = P.pad()
    local x = P.new(nil, { pad })
    x:start(1)
    x:tick()
    x.devices:focus(false)
    x.menu:focus(false)
    local tick = x.arena.world.tick
    x:tick()
    assert.are.equal("pause", x.menu:model().id)
    pad.buttons.a = true
    x.devices:focus(true)
    x.menu:focus(true)
    x:tick()
    x:pad_tap(pad, "a")
    assert.are.equal(tick, x.arena.world.tick)
    assert.are.equal("pause", x.menu:model().id)
    x:button("Resume")
    x:tick()
    assert.are.equal(0, x.arena.counts.shots)
    pad.buttons.a = false
    x:tick()
    pad.buttons.a = true
    x.devices:gamepadpressed(pad, "a")
    x:tick()
    assert.are.equal(1, x.arena.counts.shots)
  end)

  it("discards a queued event when a pad changes slots, and keeps keyboard fallback", function()
    local one, two = P.pad(), P.pad()
    local x = P.new(nil, { one, two })
    x:start(2)
    x:tick()
    one.buttons.a = true
    x.devices:gamepadpressed(one, "a")
    assert.is_true(x.devices:assign(2, { two, one }))
    x:tick()
    assert.are.equal(0, x.arena.counts.shots)
    x:tap("space")
    assert.are.equal(1, x.arena.counts.shots)
    assert.are.equal(1, x.arena.world.bullets[1].owner)
  end)
end)
