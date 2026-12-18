-- CLI: luajit tools/validate_levels.lua [--profile=campaign|arena FILE ...]
--
-- Validates level files with the non-executing loader (src/sim/level.lua,
-- G2 plan §11). Without arguments it checks every file under levels/ by
-- its location: levels/NN.lua with the campaign profile (and id = NN),
-- levels/arenas/<name>.lua with the arena profile (and name = <name>). Any
-- other file under levels/ is an error, except hidden files (.DS_Store,
-- editor swap files), which are not shipped data. The tree check also runs
-- the campaign catalog rules and the content rules of G7
-- (tools/lib/campaign_lint.lua; warnings do not fail). Exits 1 on any problem.

package.path = "./?.lua;" .. package.path
local fs = require("tools.lib.fs")
local levels = require("tools.lib.levels")
local level = require("src.sim.level")
local campaign = require("src.sim.campaign")
local lint = require("tools.lib.campaign_lint")

local M = {}

-- Returns a list of problems for one file (empty when valid).
function M.check_file(path, profile, expect)
  local text, err = fs.read(path)
  if not text then
    return { path .. ": cannot read: " .. tostring(err) }
  end
  local built, problems = level.parse(text, profile)
  local out = {}
  if not built then
    for _, p in ipairs(problems) do
      out[#out + 1] = path .. ": " .. p
    end
    return out
  end
  if profile == "campaign" and expect and built.meta.id ~= expect then
    out[#out + 1] = ("%s: id %s does not match the file name (%02d)"):format(
      path,
      tostring(built.meta.id),
      expect
    )
  elseif profile == "arena" and expect and built.name ~= expect then
    out[#out + 1] = ("%s: name %s does not match the file name (%s)"):format(
      path,
      built.name,
      expect
    )
  end
  return out
end

-- True for hidden files (.DS_Store, editor swap files): not level data.
function M.hidden(path)
  return path:match("/%.[^/]*$") ~= nil
end

-- Checks every file under levels/ except hidden files. Returns problems
-- and the number of files checked.
function M.check_tree(dir)
  local problems, n = {}, 0
  for _, path in ipairs(fs.list_files(dir or "levels")) do
    if not M.hidden(path) then
      n = n + 1
      local profile, expect = levels.profile_of(path)
      if not profile then
        problems[#problems + 1] = path
          .. ": not a level file location (levels/NN.lua or levels/arenas/<name>.lua)"
      else
        for _, p in ipairs(M.check_file(path, profile, expect)) do
          problems[#problems + 1] = p
        end
      end
    end
  end
  return problems, n
end

-- The campaign order (config/campaign.lua, G5_PLAN §6.1): every listed
-- stage must exist as levels/NN.lua. Returns a list of problems.
function M.check_campaign(cfg, exists, opts)
  if cfg == nil then
    cfg = require("config.campaign")
    opts = { complete = true }
  end
  exists = exists or function(id)
    return fs.read(("levels/%02d.lua"):format(id)) ~= nil
  end
  local ok, err = campaign.check_config(cfg, exists, opts)
  return ok and {} or { "config/campaign.lua: " .. tostring(err) }
end

-- The campaign content rules (tools/lib/campaign_lint.lua, G7) over every
-- levels/NN.lua. Returns { errors, warnings }, each prefixed by the file.
-- Load problems are not repeated here: check_tree reports them.
function M.check_content(dir)
  local out = { errors = {}, warnings = {} }
  local names = {}
  for _, path in ipairs(fs.list_files(dir or "levels")) do
    local profile = levels.profile_of(path)
    if profile == "campaign" then
      local res = lint.check_stage(assert(fs.read(path)))
      if res.id then
        names[#names + 1] = { id = res.id, name = res.name }
        for _, e in ipairs(res.errors) do
          out.errors[#out.errors + 1] = path .. ": " .. e
        end
        for _, w in ipairs(res.warnings) do
          out.warnings[#out.warnings + 1] = path .. ": " .. w
        end
      end
    end
  end
  for _, e in ipairs(lint.check_names(names)) do
    out.errors[#out.errors + 1] = e
  end
  return out
end

local function main(argv)
  local problems, n
  local profile = nil
  local files = {}
  for _, a in ipairs(argv) do
    local p = a:match("^%-%-profile=(%w+)$")
    if p then
      profile = p
    else
      files[#files + 1] = a
    end
  end
  if #files > 0 then
    if not level.PROFILES[profile] then
      io.stderr:write("validate_levels: --profile=campaign|arena required with files\n")
      os.exit(2)
    end
    problems = {}
    for _, f in ipairs(files) do
      for _, p in ipairs(M.check_file(f, profile)) do
        problems[#problems + 1] = p
      end
    end
    n = #files
  else
    problems, n = M.check_tree()
    for _, p in ipairs(M.check_campaign()) do
      problems[#problems + 1] = p
    end
    local content = M.check_content()
    for _, p in ipairs(content.errors) do
      problems[#problems + 1] = p
    end
    for _, w in ipairs(content.warnings) do
      print("levels: warning: " .. w)
    end
  end
  if #problems > 0 then
    for _, p in ipairs(problems) do
      io.stderr:write(p, "\n")
    end
    io.stderr:write(("levels: %d problem(s)\n"):format(#problems))
    os.exit(1)
  end
  print(("levels: OK (%d files)"):format(n))
end

if arg and arg[0] and arg[0]:match("validate_levels%.lua$") then
  main(arg)
end

return M
