-- tools/lib/campaign_design.lua is the machine-readable form of the campaign
-- matrix (docs/design/G7_CAMPAIGN.md §E): this spec keeps the two equal, so
-- the lint and the diagnostics never measure against stale targets.

local fs = require("tools.lib.fs")
local DESIGN = require("tools.lib.campaign_design")

local doc = assert(fs.read("docs/design/G7_CAMPAIGN.md"))

describe("campaign design data", function()
  it("has one entry per stage, matching the summary matrix", function()
    local seen = 0
    for n, d, tm, t1p, t2p in
      doc:gmatch("\n| (%d%d) |[^|]+|[^|]+|[^|]+| ([%d%.]+) | ([^|]-) |[^\n]-| (%d+) / (%d+) |")
    do
      seen = seen + 1
      local e = assert(DESIGN[tonumber(n)], n)
      assert.are.equal(tonumber(d), e.d)
      assert.are.equal(tonumber((tm:gsub("\226\136\146", "-"))), e.tm)
      assert.are.same({ tonumber(t1p), tonumber(t2p) }, { e.t1p, e.t2p })
    end
    assert.are.equal(50, seen)
    assert.are.equal(50, #DESIGN)
  end)

  it("matches each stage sheet's declared symmetry and mix line", function()
    local at = assert(doc:find("### E.4 Stage sheets", 1, true))
    local sheets = doc:sub(at, assert(doc:find("## F. Balance indicators", 1, true)))
    local starts = {}
    for pos in sheets:gmatch("()\n%*%*%d%d ") do
      starts[#starts + 1] = pos + 1
    end
    local seen = 0
    for i, from in ipairs(starts) do
      local text = sheets:sub(from, (starts[i + 1] or #sheets) - 1)
      local n = tonumber(text:match("^%*%*(%d%d) "))
      local line = text:match("\n%- %*%*Terrain[^\n]*")
      if n and line then
        seen = seen + 1
        local e = DESIGN[n]
        assert.are.equal(line:match("`(M%*?)`") or line:match("`(A)`"), e.sym, "stage " .. n)
        -- the mix line ends at the first full stop that does not split a number
        local mixline = line:match("`[^`]*`(.-)%.%s") or line
        for _, k in ipairs({ "B", "S", "W", "F", "I" }) do
          local v = mixline:match("%f[%a]" .. k .. " \226\137\136 ([%d%.]+) %%")
            or mixline:match("%f[%a]" .. k .. " ([%d%.]+) %%")
          assert.are.equal(tonumber(v) or 0, e.mix[k], ("stage %d %s"):format(n, k))
        end
      end
    end
    assert.are.equal(50, seen)
  end)
end)
