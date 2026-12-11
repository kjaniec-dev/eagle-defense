-- CLI: luajit tools/freeze_legacy.lua [--force]
--
-- Freezes the legacy (rules 1) behaviour of the golden replays from the
-- code as it stands (G5_PLAN §4.1, §7.2): for each fixture in
-- tests/fixtures/replays/ it records the checkpoint hashes, the RNG state at
-- every checkpoint tick, the RNG draw count, the final hash and a digest of
-- the complete event stream, and writes
--   tests/fixtures/legacy_frozen.lua        (all of it)
--   tests/sim/g4_frozen_checkpoints.lua     (checkpoints only, like the G1 and G3 files)
-- The output must come from the unmodified G4 baseline (main 00ca8a3);
-- tests/sim/rules_compat_spec.lua recomputes everything on every run and
-- compares it with these files. Never regenerate them: the tool refuses to
-- overwrite an existing file without --force.

package.path = "./?.lua;" .. package.path
local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local levels = require("tools.lib.levels")
local freeze = require("tools.lib.legacy_freeze")

local DIR = "tests/fixtures/replays"
local OUT_FROZEN = "tests/fixtures/legacy_frozen.lua"
local OUT_CHECKPOINTS = "tests/sim/g4_frozen_checkpoints.lua"

local function write(path, text)
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

local function quoted_list(list, per_line, indent)
  local lines = {}
  for i = 1, #list, per_line do
    local row = {}
    for j = i, math.min(i + per_line - 1, #list) do
      row[#row + 1] = ('"%s"'):format(list[j])
    end
    lines[#lines + 1] = indent .. table.concat(row, ", ") .. ","
  end
  return table.concat(lines, "\n")
end

local function main(argv)
  local force = argv[1] == "--force"
  for _, path in ipairs({ OUT_FROZEN, OUT_CHECKPOINTS }) do
    if fs.read(path) and not force then
      io.stderr:write(path, " exists; frozen data is never regenerated (use --force)\n")
      os.exit(1)
    end
  end
  local active = tuning.load()
  local names = {}
  for _, path in ipairs(fs.list_files(DIR, "%.lua$")) do
    names[#names + 1] = path:match("([^/]+)%.lua$")
  end
  table.sort(names)
  local data = {}
  for _, name in ipairs(names) do
    local r = assert(serialize.decode(assert(fs.read(DIR .. "/" .. name .. ".lua"))))
    assert(r.rules == nil, name .. ": legacy fixture must not carry rules")
    local rec = assert(freeze.probe(r, active, {
      resolve_arena = levels.read_arena,
      resolve_stage = levels.read_stage,
    }))
    rec.tuning_id = r.tuning_id
    data[name] = rec
  end

  local f = {}
  f[#f + 1] =
    "-- Legacy (rules 1) behaviour of the 11 golden replays, frozen from main 00ca8a3 (G4 merge),"
  f[#f + 1] =
    '-- before any G5 change (G5_PLAN §4.1, §7.2). Per fixture: checkpoints ("tick:hash"), the'
  f[#f + 1] =
    '-- RNG state at every checkpoint tick ("tick:state"), the total RNG draw count, the final'
  f[#f + 1] = "-- hash, the event count and a digest of the complete event stream. Produced by"
  f[#f + 1] =
    "-- tools/freeze_legacy.lua; tests/sim/rules_compat_spec.lua recomputes it on every run."
  f[#f + 1] = "-- Never regenerate this file."
  f[#f + 1] = "-- stylua: ignore"
  f[#f + 1] = "return {"
  for _, name in ipairs(names) do
    local d = data[name]
    f[#f + 1] = ("  %s = {"):format(name)
    f[#f + 1] = ('    tuning_id = "%s",'):format(d.tuning_id)
    f[#f + 1] = ('    final = "%s",'):format(d.final)
    f[#f + 1] = ("    events = %d,"):format(d.events)
    f[#f + 1] = ('    events_digest = "%s",'):format(d.events_digest)
    f[#f + 1] = ("    rng_draws = %d,"):format(d.rng_draws)
    f[#f + 1] = "    checkpoints = {"
    f[#f + 1] = quoted_list(d.checkpoints, 5, "      ")
    f[#f + 1] = "    },"
    f[#f + 1] = "    rng = {"
    f[#f + 1] = quoted_list(d.rng, 4, "      ")
    f[#f + 1] = "    },"
    f[#f + 1] = "  },"
  end
  f[#f + 1] = "}"
  f[#f + 1] = ""
  write(OUT_FROZEN, table.concat(f, "\n"))

  local c = {}
  c[#c + 1] =
    "-- Checkpoints of the eleven golden replays (nine G1-G3 and the two G4 stage goldens), frozen"
  c[#c + 1] = "-- at main 00ca8a3 (G4 merge), before any G5 change (G5_PLAN §7.2). G5 leaves every"
  c[#c + 1] =
    "-- golden file untouched; tests/sim/rules_compat_spec.lua asserts that the stored and the"
  c[#c + 1] =
    '-- recomputed checkpoints still equal this data. Each entry is "<tick>:<hash>". Never'
  c[#c + 1] = "-- regenerate this file."
  c[#c + 1] = "-- stylua: ignore"
  c[#c + 1] = "return {"
  for _, name in ipairs(names) do
    c[#c + 1] = ("  %s = {"):format(name)
    c[#c + 1] = quoted_list(data[name].checkpoints, 5, "    ")
    c[#c + 1] = "  },"
  end
  c[#c + 1] = "}"
  c[#c + 1] = ""
  write(OUT_CHECKPOINTS, table.concat(c, "\n"))
  print(("freeze_legacy: %d fixtures -> %s, %s"):format(#names, OUT_FROZEN, OUT_CHECKPOINTS))
end

main(arg)
