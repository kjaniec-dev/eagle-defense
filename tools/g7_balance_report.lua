-- Compare two full F1 diagnostic runs from tools/campaign_diag.lua.
-- Usage: luajit tools/g7_balance_report.lua BASELINE.lua CANDIDATE.lua
local diag = require("tools.lib.campaign_diag")
local design = require("tools.lib.campaign_design")
local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local config = require("config.campaign")

local function read(path)
  local bytes = assert(fs.read(path), path)
  local report = assert(serialize.decode(bytes, { max_bytes = #bytes }))
  assert(report.tier == "extended" and #report.blocking == 0, path)
  assert(#report.runs == 10400 and #report.reruns == 650, path .. ": incomplete F1 matrix")
  return report
end

local before, after = read(assert(arg[1])), read(assert(arg[2]))
assert(serialize.encode(before.matrix) == serialize.encode(after.matrix), "different matrices")
assert(
  before.fingerprint == after.fingerprint and before.tuning_id == after.tuning_id,
  "different instruments"
)

local function index(run)
  return ("%02d/%d/%s/%s/%d"):format(run.stage, run.players, run.profile, run.bot, run.seed)
end

local function validate(report)
  local records = {}
  for _, run in ipairs(report.runs) do
    local key = index(run)
    assert(not records[key], "duplicate " .. key)
    assert(run.limit == diag.budget(run.stage, run.players), "unexpected budget for " .. key)
    records[key] = run
  end
  local reruns = {}
  for _, run in ipairs(report.reruns) do
    local key = index(run)
    assert(run.seed == 1 and not reruns[key], "unexpected rerun " .. key)
    assert(serialize.encode(run) == serialize.encode(assert(records[key], key)), "drift in " .. key)
    reruns[key] = true
  end
  return records
end

local baseline, candidate = validate(before), validate(after)
local function new_metrics()
  return {
    n = 0,
    won = 0,
    hq = 0,
    lost = 0,
    drops = 0,
    picks = 0,
    timed = 0,
    stalls = 0,
    h4 = 0,
    kills = 0,
    e1 = 0,
    wins = {},
  }
end

local function add(stats, run)
  local m = run.metrics
  stats.n = stats.n + 1
  stats.lost = stats.lost + m.lives_lost[1] + m.lives_lost[2]
  stats.drops = stats.drops + m.drops
  stats.picks = stats.picks + m.pickups
  if run.reason == "hq_destroyed" then
    stats.hq = stats.hq + 1
  end
  if run.outcome == "victory" then
    stats.won = stats.won + 1
    stats.wins[#stats.wins + 1] = run.ticks
  elseif run.flags.timeout then
    stats.timed = stats.timed + 1
  end
  if run.profile == "E2" then
    stats.stalls = stats.stalls + (run.flags.stall and 1 or 0)
    stats.h4 = stats.h4 + (run.flags.h4 and 1 or 0)
  elseif run.profile == "E1" and run.bot == (run.players == 1 and "GUARD" or "PAIR") then
    stats.kills = stats.kills + m.destroyed
    stats.e1 = stats.e1 + 1
  end
end

local function pair()
  return { new_metrics(), new_metrics() }
end

local function median_seconds(stats)
  local n = #stats.wins
  if n == 0 then
    return "—"
  end
  table.sort(stats.wins)
  local lo, hi = math.floor((n + 1) / 2), math.ceil((n + 1) / 2)
  return ("%.0f"):format((stats.wins[lo] + stats.wins[hi]) / 120)
end

local function cells(p)
  local a, b = p[1], p[2]
  local function integers(key)
    return ("%d → %d"):format(a[key], b[key])
  end
  local function rate(key)
    return ("%.2f → %.2f"):format(a[key] / a.n, b[key] / b.n)
  end
  return table.concat({
    ("%.3f → %.3f"):format(1 - a.kills / (20 * a.e1), 1 - b.kills / (20 * b.e1)),
    integers("won"),
    integers("hq"),
    rate("lost"),
    rate("drops"),
    rate("picks"),
    integers("timed"),
    integers("stalls"),
    integers("h4"),
    median_seconds(a) .. " → " .. median_seconds(b),
  }, " | ")
end

local function header(first)
  print(
    "| "
      .. first
      .. " | E1 K | Wins | HQ defeats | Lives/run | Drops/run | Pickups/run | Timeouts"
      .. " | E2 stalls | E2 H4 cases | Win median (s) |"
  )
  print("|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|")
end

print([=[# G7-F difficulty report

Each value shows baseline → candidate. The fixed F1 extended matrix covers all 50 stages and both
modes, with seeds 1–16 and identical entry profiles, bots, tuning and budgets. Each main column uses
96 cases per stage and mode, or 960 per chapter and mode. K is `1 − mean kills / 20` for E1 GUARD or
PAIR only. Wins, HQ defeats, lives, pickups, drops and timeouts use all three ordinary entry
profiles. The median uses victories only. E2 stalls and H4 cases apply to the two E2 bots.
Bot results show liveness and comparative pressure. Human difficulty awaits native acceptance.
]=])
for players = 1, 2 do
  local chapters, stages = {}, {}
  for i, chapter in ipairs(config.chapters) do
    chapters[i] = pair()
    for id = chapter.first, chapter.last do
      stages[id] = pair()
    end
  end
  for key, a in pairs(baseline) do
    local b = assert(candidate[key], key)
    if before.static[a.stage].file_sha256 == after.static[a.stage].file_sha256 then
      assert(serialize.encode(a) == serialize.encode(b), "unchanged stage drift " .. key)
    end
    if a.players == players and a.profile ~= "SOLO2P" then
      local chapter = math.floor((a.stage - 1) / 10) + 1
      add(chapters[chapter][1], a)
      add(chapters[chapter][2], b)
      add(stages[a.stage][1], a)
      add(stages[a.stage][2], b)
    end
  end
  print(("\n## %dP by chapter\n"):format(players))
  header("Chapter")
  for i, chapter in ipairs(config.chapters) do
    print(("| %s | %s |"):format(chapter.env, cells(chapters[i])))
  end
  print(("\n## %dP by stage\n"):format(players))
  header("Stage / design D")
  for id, p in ipairs(stages) do
    assert(p[1].n == 96 and p[2].n == 96 and p[1].e1 == 16 and p[2].e1 == 16)
    print(("| %02d / %.1f | %s |"):format(id, design[id].d, cells(p)))
  end
end
