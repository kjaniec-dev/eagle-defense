-- CLI: luajit tools/update_goldens.lua [--check] [FIXTURE ...]
--
-- The only way to (re)generate golden replay checkpoints
-- (TECHNICAL_DESIGN §10). For every fixture (default: all of
-- tests/fixtures/replays/*.lua) it runs the recorded InputFrames with the
-- active tuning from config/tuning.lua, then rewrites tuning_id,
-- tuning_version and checkpoints in canonical form. Every regeneration must
-- be called out in the PR. The tuning_id is per rules profile (G5_PLAN
-- §7.2): a replay without `rules` (or with rules = 1) gets the G1-G4 id,
-- which the G5 keys cannot change; rules 2 gets the id over all keys. The
-- header's rules, carry and item_kinds are validated and passed through,
-- never written. The 11 legacy goldens are never regenerated in G5: this tool
-- REFUSES to rewrite an existing rules-1 (legacy) fixture whose regenerated
-- text differs from the file (it still reports an up-to-date one), whatever
-- the reason. The three rules-2 G5 goldens (`_g5_`) are frozen in G6 as well:
-- the tool refuses to rewrite them (G6_PLAN §6.4, C4). Only the rules-3 G6
-- fixtures (tools/gen_g6_replay_inputs.lua; rules 2 and 3 fixtures that are not
-- frozen) can be created or regenerated, with a call-out in the PR.
--
--   --check  only verify; exit 1 when a fixture is out of date
--
-- Replays recorded with a debug-tuned (F5 overlay) tuning are refused:
-- they do not represent committed tuning.
--
-- Arena identity (G2 clarification C3): this tool never writes arena_id. A
-- fixture of a level-format arena without arena_id, or with an arena_id
-- that does not match the arena file, is refused, so a regeneration cannot
-- silently absorb an arena change; re-author the inputs with the generator
-- (tools/gen_g2_replay_inputs.lua) and call it out in the PR. Stage replays
-- (G4 C5) are treated the same way: stage_id is never written, and a missing
-- or mismatched one is refused (tools/gen_g4_replay_inputs.lua re-authors).

package.path = "./?.lua;" .. package.path
local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local replay = require("src.sim.replay")
local levels = require("tools.lib.levels")

local DIR = "tests/fixtures/replays"

local M = {}

-- Regenerates one replay table in memory. Returns the updated table, or nil
-- and an error message. opts.resolve_arena defaults to levels/arenas/,
-- opts.resolve_stage to levels/NN.lua.
function M.regenerate(r, active, opts)
  opts = opts or {}
  local ok, err = replay.check(r, active)
  if not ok then
    return nil, err
  end
  if r.debug_tuned then
    return nil,
      ("replay %s is debug_tuned (F5 overlay); refusing to make it a golden"):format(r.name)
  end
  local copy = serialize.decode(serialize.encode(r))
  copy.tuning_id, copy.tuning_version = tuning.id_for(active, replay.rules_of(r)), active.version
  local result, run_err = replay.run(copy, active, {
    resolve_arena = opts.resolve_arena or levels.read_arena,
    resolve_stage = opts.resolve_stage or levels.read_stage,
  })
  if not result then
    return nil, run_err
  end
  copy.checkpoints = result.checkpoints
  return copy
end

local function main(argv)
  local check_only = false
  local files = {}
  for _, a in ipairs(argv) do
    if a == "--check" then
      check_only = true
    else
      files[#files + 1] = a
    end
  end
  if #files == 0 then
    files = fs.list_files(DIR, "%.lua$")
  end
  local active = tuning.load()
  local failed = 0
  for _, path in ipairs(files) do
    local text = assert(fs.read(path), "cannot read " .. path)
    local r, err = serialize.decode(text)
    local updated
    if r then
      updated, err = M.regenerate(r, active)
    end
    if not updated then
      io.stderr:write(path, ": ", tostring(err), "\n")
      failed = failed + 1
    else
      local out = serialize.encode(updated)
      if out == text then
        print(("goldens: %s up to date (%d checkpoints)"):format(path, #updated.checkpoints))
      elseif replay.rules_of(updated) == 1 then
        io.stderr:write(
          path,
          ": refusing to rewrite a legacy (rules 1) golden; the G1-G4 fixtures are never "
            .. "regenerated in G5 (G5_PLAN §7.2)\n"
        )
        failed = failed + 1
      elseif path:find("_g5_", 1, true) then
        io.stderr:write(
          path,
          ": refusing to rewrite a rules-2 G5 golden; the 14 files that existed before G6 "
            .. "stay byte for byte as they are (G6_PLAN §6.4)\n"
        )
        failed = failed + 1
      elseif check_only then
        io.stderr:write(path, ": out of date; run luajit tools/update_goldens.lua\n")
        failed = failed + 1
      else
        local f = assert(io.open(path, "wb"))
        f:write(out)
        f:close()
        print(("goldens: %s REGENERATED (%d checkpoints)"):format(path, #updated.checkpoints))
      end
    end
  end
  if failed > 0 then
    os.exit(1)
  end
end

if arg and arg[0] and arg[0]:match("update_goldens%.lua$") then
  main(arg)
end

return M
