-- CLI: luajit tools/campaign_diag.lua [--tier=gate|extended] [--stages=1,2]
--        [--players=1,2] [--seeds=1-16] [--profiles=E0,E1,E2]
--        [--bots=HUNT,GUARD,PAIR] [--ticks=N] [--no-solo] [--no-chain]
--        [--out=DIR]
--
-- Campaign diagnostics (G7_PLAN §6.3; tools/lib/campaign_diag.lua). The
-- default is the extended tier (`make campaign-diag`), which is outside make
-- check. DIR/<tier>.md summarizes the executed matrix and DIR/<tier>.lua
-- preserves per-run data (default DIR: build/campaign-diag).
-- Exit status: 0, 1 (a blocking failure; flags never fail), 2 (usage).

package.path = "./?.lua;" .. package.path
local diag = require("tools.lib.campaign_diag")
local serialize = require("src.core.serialize")

local function usage(msg)
  io.stderr:write("campaign_diag: ", msg, "\n")
  os.exit(2)
end

-- "1,2,5-8" -> { 1, 2, 5, 6, 7, 8 }, each within lo..hi.
local function numbers(flag, text, lo, hi)
  local out = {}
  for part in (text .. ","):gmatch("([^,]*),") do
    local a, b = part:match("^(%d+)%-(%d+)$")
    a, b = tonumber(a or part:match("^%d+$")), tonumber(b or part:match("^%d+$"))
    if not a or not b or a < lo or b > hi or a > b then
      usage(("%s: numbers %d..%d expected, got %q"):format(flag, lo, hi, text))
    end
    for n = a, b do
      out[#out + 1] = n
    end
  end
  return out
end

local function names(flag, text, allowed)
  local out = {}
  for part in (text .. ","):gmatch("([^,]*),") do
    if not allowed[part] then
      usage(("%s: unknown value %q"):format(flag, part))
    end
    out[#out + 1] = part
  end
  return out
end

local function parse(argv)
  local opts = { tier = "extended" }
  local out = "build/campaign-diag"
  for _, a in ipairs(argv) do
    local k, v = a:match("^(%-%-[%w-]+)=(.+)$")
    if a == "--no-solo" then
      opts.solo = false
    elseif a == "--no-chain" then
      opts.chain = false
    elseif k == "--tier" and (v == "gate" or v == "extended") then
      opts.tier = v
    elseif k == "--stages" then
      opts.stages = numbers(k, v, 1, 50)
    elseif k == "--players" then
      opts.players = numbers(k, v, 1, 2)
    elseif k == "--seeds" then
      opts.seeds = numbers(k, v, 1, 1000000)
    elseif k == "--ticks" then
      if not v:match("^%d+$") then
        usage("--ticks: a single integer in 1..10000000 is required")
      end
      opts.ticks = numbers(k, v, 1, 10000000)[1]
    elseif k == "--profiles" then
      opts.profiles = names(k, v, { E0 = true, E1 = true, E2 = true })
    elseif k == "--bots" then
      opts.bots = names(k, v, { HUNT = true, GUARD = true, PAIR = true })
    elseif k == "--out" then
      out = v
    else
      usage("unknown argument " .. a)
    end
  end
  return opts, out
end

local function write(path, data)
  local f = assert(io.open(path, "wb"))
  assert(f:write(data))
  assert(f:close())
end

local function main(argv)
  local opts, dir = parse(argv)
  local t0, c0 = os.time(), os.clock()
  opts.progress = function(stage, players)
    print(("campaign_diag: stage %02d %dP done (%d s)"):format(stage, players, os.time() - t0))
    io.stdout:flush()
  end
  local report = diag.execute(opts)
  report.elapsed = { cpu = os.clock() - c0, wall = os.time() - t0 }
  assert(os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'") == 0)
  local path = ("%s/%s"):format(dir, opts.tier)
  write(path .. ".md", diag.render(report, report.elapsed))
  write(path .. ".lua", serialize.encode(report))
  local summary = "campaign_diag: %d runs, %d blocking, %d flags, %d soft flags"
  print(
    summary:format(#report.runs, #report.blocking, #report.flags, #report.soft)
      .. ("; reports %s.md and %s.lua"):format(path, path)
  )
  for _, b in ipairs(report.blocking) do
    io.stderr:write("BLOCKING ", b, "\n")
  end
  os.exit(#report.blocking > 0 and 1 or 0)
end

main(arg)
