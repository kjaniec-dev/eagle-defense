local arena = require("src.app.states.arena")
local env = require("src.render.env")
local gfx = require("tests.render.gfx_stub")
local fs = require("tools.lib.fs")
local profiles = require("config.presentation").ENVIRONMENTS
local serialize = require("src.core.serialize")
local plan = require("src.render.terrain_plan")
local terrain_view = require("src.render.terrain_view")
local atlas = require("src.render.atlas")
local campaign = require("tests.sim.campaign_helpers")
local bot = require("src.app.stage_bot")
local sim = require("src.sim.sim")
local levels = require("tools.lib.levels")
local args = require("src.app.args")

local TERRAIN = "assets/sprites/terrain.png"
local FIXTURE = "tests/fixture_terrain.lua"
local FIXTURE_PNG = "tests/fixture_terrain.png"
local meta = assert(serialize.decode(assert(fs.read(atlas.TERRAIN))))
meta.image = FIXTURE_PNG
local ground = meta.sprites.ground
ground.rects.fixture, ground.rects.classic = ground.rects.classic, nil

describe("environment resources in the stage flow", function()
  local stub, restore, seed, original

  before_each(function()
    seed, arena.SEED = arena.SEED, campaign.CHAIN_SEED
    stub, restore = gfx.install()
    original = profiles.countryside
    profiles.countryside = { terrain = FIXTURE, variant = "fixture" }
    local read, new_image = stub.love.filesystem.read, stub.love.graphics.newImage
    stub.love.filesystem.read = function(path)
      return path == FIXTURE and serialize.encode(meta) or read(path)
    end
    stub.love.graphics.newImage = function(path, ...)
      if path == FIXTURE_PNG then
        local image = new_image(TERRAIN, ...)
        image.path = path
        return image
      end
      return new_image(path, ...)
    end
    for _, name in ipairs({
      "brick",
      "water",
      "ice",
      "forest",
      "forest_band_n",
      "forest_band_s",
      "forest_band_e",
      "forest_band_w",
      "glint",
      "scorch",
      "rubble",
    }) do
      local rects = meta.sprites[name].rects
      rects.fixture = rects.classic or rects.fixture
      rects.classic = nil
    end
  end)

  after_each(function()
    profiles.countryside = original
    restore()
    arena.SEED = seed
  end)

  local function new(stage, cross, override)
    local resources = env.new()
    local st = arena.new({
      stage = stage,
      players = 2,
      rules = 2,
      env = override,
      environments = resources,
      read_stage = function(id)
        local stage_bytes = levels.read_stage(id)
        if cross and id == 2 then
          local built = assert(serialize.decode(stage_bytes))
          built.env = "countryside"
          return serialize.encode(built)
        end
        return stage_bytes
      end,
      warm = {
        derived = function() end,
        terrain = function(p, w)
          terrain_view.sync(p.terrain, stub.love.graphics, w.cells)
        end,
      },
    })
    st:enter()
    return st
  end

  local function draw(st)
    st:draw()
    return st.pres.terrain
  end

  local function live_images()
    local paths = {}
    for _, img in ipairs(stub.images) do
      if not img.released and (img.path == TERRAIN or img.path == FIXTURE_PNG) then
        paths[#paths + 1] = img.path
      end
    end
    return paths
  end

  local function tally(st)
    local driver = bot.new()
    for _ = 1, 15000 do
      st:tick(bot.frame(driver, st.world))
      if st.phase == "tally" then
        for _ = 1, arena.TALLY_MIN_TICKS do
          st:tick(args.stage_smoke_frame(120))
        end
        for _ = 1, #arena.WARM_STEPS do
          st:warm_frame()
        end
        return st.prep.parts.pres.terrain
      end
    end
    error("stage 01 did not reach its tally")
  end

  local function assert_released(old, batch, anim, cache, canopy)
    assert.is_true(batch.released)
    assert.is_true(anim.released)
    assert.is_true(cache.released)
    assert.is_true(canopy.released)
    assert.is_nil(old.batch)
    assert.is_nil(old.anim)
  end

  it("binds direct entry and repeated F2, F6 and chapter jumps to their atlas", function()
    local st = new(2, true)
    st.session.stages = { 1, 2 } -- the two-stage atlas fixture
    local tv = draw(st)
    assert.equal("countryside", st.pres.env)
    assert.same({ FIXTURE_PNG }, live_images())
    local fixture_image = tv.batch:getTexture()
    local quad = atlas.subquad(FIXTURE, "ground", "fixture", 1, 0, 0, 6, 6)
    for _, key in ipairs({ "f2", "shift_f6", "f6", "shift_f6", "f6", "f6" }) do
      local batch, anim, cache, canopy = tv.batch, tv.anim, tv.canvas, tv.canopy
      local old = tv
      st:keypressed(key)
      tv = draw(st)
      local want = st.stage == 2 and FIXTURE_PNG or TERRAIN
      assert.same({ want }, live_images())
      assert.equal(want, tv.batch:getTexture().path)
      assert.equal(tv.batch:getTexture(), tv.anim:getTexture())
      assert_released(old, batch, anim, cache, canopy)
      if key == "f2" then
        assert.equal(fixture_image, tv.batch:getTexture())
        assert.is_nil(quad.released)
      end
    end
    assert.is_true(fixture_image.released)
    assert.is_true(quad.released)
    st:keypressed("f6")
    assert.equal(FIXTURE_PNG, draw(st).batch:getTexture().path)
    assert.are_not.equal(quad, atlas.subquad(FIXTURE, "ground", "fixture", 1, 0, 0, 6, 6))
  end)

  for _, last in ipairs({ 10, 20, 30, 40 }) do
    it(
      ("warms and releases the production terrain resources at %02d -> %02d"):format(last, last + 1),
      function()
        profiles.countryside = original
        local st = new(last, false)
        local previous = draw(st)
        local batch, anim, cache, canopy =
          previous.batch, previous.anim, previous.canvas, previous.canopy
        local old_image = batch:getTexture()
        local old_quad =
          atlas.subquad(previous.profile.terrain, "ground", previous.profile.variant, 1, 0, 0, 6, 6)
        st.world.clear_at = st.world.tick + 1
        local successor = tally(st)
        local image = successor.batch:getTexture()
        local _, name = require("src.sim.campaign").chapter_of(last + 1)
        assert.equal(("assets/sprites/terrain_%s.png"):format(name), image.path)
        assert.equal(old_image, previous.batch:getTexture())
        assert.is_false(old_image.released == true)
        st:keypressed("return")
        assert.equal(last + 1, st.stage)
        assert.equal(successor, draw(st))
        assert.equal(image, successor.anim:getTexture())
        assert.is_false(image.released == true)
        assert_released(previous, batch, anim, cache, canopy)
        assert.is_true(old_image.released)
        assert.is_true(old_quad.released)
      end
    )
  end

  for _, cross in ipairs({ false, true }) do
    it(
      "warms and installs the successor behind the tally (cross = " .. tostring(cross) .. ")",
      function()
        local st = new(1, cross)
        local old = draw(st)
        local old_batch = old.batch
        local image = old_batch:getTexture()
        local successor = tally(st)
        local next_path = cross and FIXTURE_PNG or TERRAIN
        assert.equal(next_path, successor.batch:getTexture().path)
        assert.equal(image, old_batch:getTexture())
        assert.same(cross and { TERRAIN, FIXTURE_PNG } or { TERRAIN }, live_images())
        assert.equal(0, successor.stats.partial)
        st:keypressed("return")
        assert.equal(successor, draw(st))
        assert.equal(1, successor.stats.full)
        assert.equal(2, st.stage)
        assert.same({ next_path }, live_images())
        assert.is_true(old_batch.released)
        assert.equal(cross, image.released == true)
      end
    )
  end

  it("F2 abandons warmed resources and R returns from the last stage to the entry atlas", function()
    local st = new(1, true)
    draw(st)
    local successor = tally(st)
    local batch, anim, cache, canopy =
      successor.batch, successor.anim, successor.canvas, successor.canopy
    local image = batch:getTexture()
    st:keypressed("r") -- existing tally behaviour: R does not skip it
    assert.equal("tally", st.phase)
    assert.same({ TERRAIN, FIXTURE_PNG }, live_images())
    st:keypressed("f2")
    assert_released(successor, batch, anim, cache, canopy)
    assert.is_true(image.released)
    assert.same({ TERRAIN }, live_images())
    draw(st)
    tally(st)
    st:keypressed("return")
    local tv = draw(st)
    image = tv.batch:getTexture()
    -- Finish the session through the normal outcome path. A destroyed HQ
    -- ends stage 02 on the next InputFrame.
    st.world.hq.alive = false
    st:tick(args.stage_smoke_frame(120))
    assert.equal("over", st.phase)
    st:keypressed("r")
    draw(st)
    assert.equal(1, st.stage)
    assert.is_true(image.released)
    assert.same({ TERRAIN }, live_images())
  end)

  it("keeps the environmental override out of the replay and simulation", function()
    local st = new(1, false)
    local hash, header = sim.hash(st.world), st.recording.header
    st = new(1, false, "countryside")
    assert.equal(hash, sim.hash(st.world))
    assert.same(header, st.recording.header)
    assert.equal("countryside", st.pres.env)
    assert.equal(FIXTURE_PNG, draw(st).batch:getTexture().path)
  end)

  it("changes field variants without changing directional terrain ops", function()
    local cells = new(2, true).world.cells
    local normal = plan.all_static(cells, cells)
    local variant = plan.all_static(cells, cells, "fixture")
    assert.equal("classic", normal[1].v)
    assert.equal("fixture", variant[1].v)
    for i, op in ipairs(normal) do
      if op.v == "classic" then
        op.v = "fixture"
      end
      assert.same(op, variant[i])
    end
  end)
end)
