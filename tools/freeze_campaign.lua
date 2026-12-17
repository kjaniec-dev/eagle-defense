-- CLI: luajit tools/freeze_campaign.lua --check
--      luajit tools/freeze_campaign.lua --lock --stages=1,2
--      luajit tools/freeze_campaign.lua --candidate [--stages=3,4,...]
--
-- The content identity manifests of the campaign (G7_PLAN §2.3, F2). Per
-- stage: the sha256 of levels/NN.lua, the 1P and 2P stage_id, the environment
-- and the name.
--   tests/fixtures/campaign_v1.lock.lua       production lock. --lock only
--       appends the named stages; a locked entry is never rewritten.
--   tests/fixtures/campaign_v1.candidate.lua  candidate content before
--       balance approval; --candidate rewrites it (default: every listed
--       stage).
--   --check requires all 50 stages in the production lock and verifies
--       the candidate if present.
-- Exit status: 0, 1 (a mismatch or a refusal), 2 (usage).

package.path = "./?.lua;" .. package.path
local fs = require("tools.lib.fs")
local sha256 = require("tools.lib.sha256")
local level = require("src.sim.level")
local config = require("config.campaign")

local M = {}

M.LOCK = "tests/fixtures/campaign_v1.lock.lua"
M.CANDIDATE = "tests/fixtures/campaign_v1.candidate.lua"

local FIELDS = { "env", "file_sha256", "name", "stage_id_1p", "stage_id_2p" }

local function ids_of(stages)
  local ids = {}
  for id in pairs(stages) do
    ids[#ids + 1] = id
  end
  table.sort(ids)
  return ids
end

-- The manifest entry of stage `id` with level text `text`.
function M.entry(id, text)
  local built, problems = level.parse(text, "campaign")
  assert(built, problems and table.concat(problems, "; "))
  assert(built.meta.id == id, ("stage %02d: the file declares id %d"):format(id, built.meta.id))
  return {
    file_sha256 = sha256.hex(text),
    stage_id_1p = level.stage_id(built, 1),
    stage_id_2p = level.stage_id(built, 2),
    env = built.meta.env,
    name = built.name,
  }
end

local function current(id)
  local text = fs.read(level.stage_file(id))
  if not text then
    return nil, ("stage %02d: %s is missing"):format(id, level.stage_file(id))
  end
  return M.entry(id, text)
end

-- Differences between a manifest and the level files, as a list of messages.
function M.verify(manifest)
  local problems = {}
  if manifest.version ~= config.version then
    problems[#problems + 1] = ("version: manifest %s, campaign %s"):format(
      tostring(manifest.version),
      tostring(config.version)
    )
  end
  for _, id in ipairs(ids_of(manifest.stages)) do
    local now, err = current(id)
    if not now then
      problems[#problems + 1] = err
    else
      for _, field in ipairs(FIELDS) do
        local want = manifest.stages[id][field]
        if now[field] ~= want then
          problems[#problems + 1] = ("stage %02d: %s is %q, the manifest says %q"):format(
            id,
            field,
            now[field],
            tostring(want)
          )
        end
      end
    end
  end
  return problems
end

-- Appends `entries` (by stage id) to a manifest (nil: an empty one). A locked
-- stage may only be given again unchanged. Returns the new manifest, or nil
-- and a message.
function M.merge(manifest, version, entries)
  if manifest and manifest.version ~= version then
    return nil,
      ("version: the lock is version %s, not %s"):format(
        tostring(manifest.version),
        tostring(version)
      )
  end
  local stages = {}
  for id, e in pairs(manifest and manifest.stages or {}) do
    stages[id] = e
  end
  for _, id in ipairs(ids_of(entries)) do
    local old = stages[id]
    if old then
      for _, field in ipairs(FIELDS) do
        if old[field] ~= entries[id][field] then
          local msg = "stage %02d is already locked and its %s differs; never rewritten"
          return nil, msg:format(id, field)
        end
      end
    else
      stages[id] = entries[id]
    end
  end
  return { version = version, stages = stages }
end

function M.render(version, stages, header)
  local out = {}
  for _, line in ipairs(header) do
    out[#out + 1] = "-- " .. line
  end
  out[#out + 1] = "-- stylua: ignore"
  out[#out + 1] = "return {"
  out[#out + 1] = ("  version = %d,"):format(version)
  out[#out + 1] = "  stages = {"
  for _, id in ipairs(ids_of(stages)) do
    out[#out + 1] = ("    [%d] = {"):format(id)
    for _, field in ipairs(FIELDS) do
      out[#out + 1] = ("      %s = %q,"):format(field, stages[id][field])
    end
    out[#out + 1] = "    },"
  end
  out[#out + 1] = "  },"
  out[#out + 1] = "}"
  out[#out + 1] = ""
  return table.concat(out, "\n")
end

local HEADERS = {
  [M.LOCK] = {
    "Production identity lock of campaign version 1 (G7_PLAN §2.3, F2). Append-only:",
    "written by tools/freeze_campaign.lua --lock; a locked entry is never changed.",
  },
  [M.CANDIDATE] = {
    "Candidate identities of campaign content awaiting balance approval (G7_PLAN §2.3,",
    "F2). Written by tools/freeze_campaign.lua --candidate; not the production lock.",
  },
}

local function load_manifest(path)
  if not fs.read(path) then
    return nil
  end
  local manifest = assert(loadfile(path))()
  assert(
    type(manifest) == "table" and type(manifest.stages) == "table",
    path .. ": invalid manifest"
  )
  return manifest
end

local function write(path, manifest)
  local f = assert(io.open(path, "wb"))
  f:write(M.render(manifest.version, manifest.stages, HEADERS[path]))
  f:close()
end

local function parse_stages(list)
  local ids = {}
  for part in (list .. ","):gmatch("([^,]*),") do
    local n = part:match("^%d+$") and tonumber(part)
    if not n or n < 1 or n > 50 then
      return nil
    end
    ids[#ids + 1] = n
  end
  return ids
end

local function fail(code, ...)
  io.stderr:write("freeze_campaign: ", ...)
  io.stderr:write("\n")
  os.exit(code)
end

local function main(argv)
  local mode, ids
  for _, a in ipairs(argv) do
    local list = a:match("^%-%-stages=(.*)$")
    if list then
      ids = parse_stages(list) or fail(2, "--stages: numbers 1..50 separated by commas")
    elseif (a == "--check" or a == "--lock" or a == "--candidate") and not mode then
      mode = a:sub(3)
    else
      fail(2, "unknown argument ", a)
    end
  end
  if not mode then
    fail(2, "one of --check, --lock, --candidate is required")
  end

  if mode == "check" then
    local lock = load_manifest(M.LOCK) or fail(1, M.LOCK, " is missing")
    local problems, checked = {}, 0
    for id = 1, 50 do
      if not lock.stages[id] then
        problems[#problems + 1] = ("%s: missing stage %02d"):format(M.LOCK, id)
      end
    end
    for i, m in ipairs({ lock, load_manifest(M.CANDIDATE) }) do
      checked = checked + 1
      local path = i == 1 and M.LOCK or M.CANDIDATE
      for _, p in ipairs(M.verify(m)) do
        problems[#problems + 1] = path .. ": " .. p
      end
    end
    if #problems > 0 then
      fail(1, "\n  ", table.concat(problems, "\n  "))
    end
    print(("freeze_campaign: %d manifest(s) match the level files"):format(checked))
    return
  end

  if mode == "lock" and not ids then
    fail(2, "--lock needs an explicit --stages=")
  end
  ids = ids or config.stages
  local entries = {}
  for _, id in ipairs(ids) do
    local e, err = current(id)
    entries[id] = e or fail(1, err)
  end

  if mode == "candidate" then
    write(M.CANDIDATE, { version = config.version, stages = entries })
    print(("freeze_campaign: candidate written (%d stages)"):format(#ids_of(entries)))
    return
  end

  local lock = load_manifest(M.LOCK)
  if lock then
    local problems = M.verify(lock)
    if #problems > 0 then
      fail(1, "the lock does not match the files:\n  ", table.concat(problems, "\n  "))
    end
  end
  local merged, err = M.merge(lock, config.version, entries)
  if not merged then
    fail(1, err)
  end
  local added = #ids_of(merged.stages) - (lock and #ids_of(lock.stages) or 0)
  if added == 0 then
    print("freeze_campaign: already locked, nothing written")
    return
  end
  write(M.LOCK, merged)
  print(("freeze_campaign: %d stage(s) added to the lock"):format(added))
end

if arg and arg[0] and arg[0]:match("freeze_campaign%.lua$") then
  main(arg)
end

return M
