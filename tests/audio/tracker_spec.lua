local config = require("config.music")
local fs = require("tools.lib.fs")
local tracker = require("tools.music.tracker")

local themes = {
  { "classic", 132, 4, 4, 52, { 2, 5, 9, 0, 11, 9, 7, 5, 2 } },
  { "countryside", 252, 6, 8, 64, { 7, 11, 2, 5, 4, 2, 0, 11, 7 } },
  { "industrial", 140, 4, 4, 56, { 4, 7, 11, 2, 4, 7, 11, 2, 11, 7, 5, 4 } },
  { "winter", 96, 3, 4, 48, { 11, 2, 6, 9, 7, 6, 4, 2, 11 } },
  { "stronghold", 152, 4, 4, 64, { 0, 3, 7, 11, 8, 7, 5, 3, 0 } },
}

describe("production tracker scores", function()
  for _, expected in ipairs(themes) do
    local env, tempo, beats, unit, bars, motif = unpack(expected)
    it("states the approved " .. env .. " motif and maps each exact bar frame", function()
      local score = tracker.load("theme_" .. env)
      local data, lead = score.data, {}
      assert.are.same({ beats, unit }, data.meter)
      assert.are.equal(tempo, data.tempo)
      assert.are.equal(bars, #score.bars)
      assert.is_true(score.samples >= 90 * 44100 and score.samples <= 105 * 44100)
      assert.are.same(score.bars, config.themes[env].bar_frames)
      for i = 1, score.rows do
        assert.are.equal(math.floor(i * 2646000 / (tempo * data.rows_per_beat)), score.offsets[i])
      end
      for _, pattern in ipairs(data.order) do
        for _, row in ipairs(score.patterns[pattern].lead) do
          if row and row.note and #lead < #motif then
            lead[#lead + 1] = row.note % 12
          end
        end
        if #lead == #motif then
          break
        end
      end
      assert.are.same(motif, lead)
      local stinger = tracker.load("stinger_start_" .. env)
      local head = {}
      for _, row in ipairs(stinger.patterns[stinger.data.order[1]].lead) do
        if row and row.note then
          head[#head + 1] = row.note % 12
        end
      end
      assert.are.same({ unpack(motif, 1, 4) }, head)
      assert.are.equal(154350, stinger.samples)
    end)
  end

  it("rejects executable data, unknown keys, sparse orders and invalid rows", function()
    local good = assert(fs.read("art/audio/music/theme_classic.lua"))
    local function rejects(pattern, replacement)
      local bad, changed = good:gsub(pattern, replacement, 1)
      assert.are.equal(1, changed)
      assert.has_error(function()
        tracker.parse(bad)
      end)
    end
    rejects("format = 1", "format = 2")
    rejects("format = 1", "format = os.execute('invalid')")
    rejects("format = 1", "format = 1, unrelated = true")
    rejects("order = {", 'order = { [100] = "A01",')
    rejects('"A01"', '"missing"')
    rejects("D%-4/13", "D-8/13")
    rejects("D%-4/13", "D-4/16")
    rejects("D%-4/13", "")
    rejects("lp = 3100", "lp = false")
    rejects('loop = "whole"', 'loop = "none"')
  end)
end)
