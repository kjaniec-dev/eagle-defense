local config = require("config.audio")
local render = require("tools.sfx.render")
local wav = require("tools.audio_lib.wav")
local tables = require("tools.audio_lib.tables")
local fs = require("tools.lib.fs")
local loud = require("tools.audio_lib.loudness")

describe("offline SFX synthesis", function()
  it("writes the exact little-endian 44-byte PCM header and signed samples", function()
    local bytes = wav.encode({ 1, -32768, 32767 }, 1)
    assert.are.equal(
      "RIFF\042\000\000\000WAVEfmt \016\000\000\000\001\000\001\000"
        .. "\068\172\000\000\136\088\001\000\002\000\016\000data\006\000\000\000"
        .. "\001\000\000\128\255\127",
      bytes
    )
    assert.are.same({ 1, -32768, 32767 }, wav.decode(bytes, 1))
    assert.is_nil(wav.validate(bytes:sub(1, -2), 1))
    assert.is_nil(wav.validate(bytes, 2))
  end)

  it("pins the sine and soft-clip lookup values within one LSB", function()
    assert.are.equal(4096, #tables.sine)
    assert.are.equal(1024, #tables.clip)
    for i, x in ipairs(tables.sine) do
      assert.near(32767 * math.sin((i - 1) * math.pi / 2048), x, 1)
    end
    for i, x in ipairs(tables.clip) do
      assert.near(32767 * math.tanh((i - 1) * 4 / 1023), x, 1)
    end
  end)

  it("rejects unknown fields, wrong variants and invalid layer data", function()
    local recipe = render.load("shot_player")
    recipe.layers[1].typo = true
    assert.has_error(function()
      render.validate(recipe, recipe.id)
    end)
    recipe.layers[1].typo = nil
    recipe.layers[1].gain = -1
    assert.has_error(function()
      render.validate(recipe, recipe.id)
    end)
    recipe.layers[1].gain = 1
    table.remove(recipe.variants)
    assert.has_error(function()
      render.validate(recipe, recipe.id)
    end)
  end)

  for _, cue in ipairs(config.order) do
    it("rebuilds every " .. cue .. " variant within its approved targets", function()
      local recipe = render.load(cue)
      for variant = 1, #recipe.variants do
        local path = config.asset(cue, variant)
        local samples = render.samples(recipe, variant)
        local bytes = wav.encode(samples, 1)
        assert.are.equal(assert(fs.read(path)), bytes)
        assert.are.equal(#samples, wav.validate(bytes, 1))
        local measured = loud.measure(samples, 1)
        assert.near(config.cues[cue].target, measured.momentary, 1.5)
        assert.is_true(measured.peak <= -1)
      end
    end)
  end
end)
