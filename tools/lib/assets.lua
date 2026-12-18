-- Asset provenance rules (docs/ART_DIRECTION.md §7).
-- Every shipped file under assets/ must have a manifest entry with author,
-- license, source and tool, and (G7_PLAN §5.4, T-11): ai_assisted, generator,
-- params, reproducibility, the sha256 of the shipped file and third_party
-- (the authoring tools from outside the repository). Placeholder status must
-- match the filename.

local M = {}

M.EXEMPT = {
  ["assets/manifest.lua"] = true,
  ["assets/PROVENANCE.md"] = true,
}
M.REQUIRED_FIELDS =
  { "author", "license", "source", "tool", "generator", "params", "reproducibility" }
-- reproducibility: one of these, or "pcm-exact; encoded by <encoder> ..."
M.REPRODUCIBILITY = { ["bit-exact"] = true, manual = true }
M.ENCODED = "^pcm%-exact; encoded by %S"

local function filled(v)
  return type(v) == "string" and v ~= ""
end

-- A list (keys 1..n) of { name, license, role = "authoring tool" }.
local function authoring_tools(list)
  if type(list) ~= "table" then
    return false
  end
  local count = 0
  for _ in pairs(list) do
    count = count + 1
  end
  for i = 1, count do
    local t = list[i]
    if
      not (type(t) == "table" and filled(t.name) and filled(t.license))
      or t.role ~= "authoring tool"
    then
      return false
    end
  end
  return true
end

local function check_provenance(path, e, hash_of, add)
  if type(e.ai_assisted) ~= "boolean" then
    add("manifest entry lacks 'ai_assisted' (true or false)")
  end
  local r = e.reproducibility
  if filled(r) and not (M.REPRODUCIBILITY[r] or r:match(M.ENCODED)) then
    add("unknown reproducibility '" .. r .. "'")
  end
  local h = e.sha256
  if not (type(h) == "string" and #h == 64 and h:match("^[0-9a-f]+$")) then
    add("manifest entry lacks 'sha256' (64 lower-case hex digits)")
  elseif hash_of and hash_of(path) ~= h then
    add("'sha256' does not match the file")
  end
  if not authoring_tools(e.third_party) then
    add("'third_party' must list { name, license, role = \"authoring tool\" } (or be empty)")
  end
end

-- files: a sorted list of paths found on disk. manifest: { files = { [path] = entry } }.
-- hash_of(path) (optional) returns the sha256 of a file.
function M.check(files, manifest, hash_of)
  local problems = {}
  local entries = (manifest and manifest.files) or {}
  local on_disk = {}

  for _, path in ipairs(files) do
    if not M.EXEMPT[path] then
      on_disk[path] = true
      local e = entries[path]
      if not e then
        problems[#problems + 1] = path .. ": missing manifest entry"
      else
        local function add(msg)
          problems[#problems + 1] = path .. ": " .. msg
        end
        for _, field in ipairs(M.REQUIRED_FIELDS) do
          if not filled(e[field]) then
            add("manifest entry lacks '" .. field .. "'")
          end
        end
        check_provenance(path, e, hash_of, add)
        local named = path:find("PLACEHOLDER", 1, true) ~= nil
        if named ~= (e.placeholder == true) then
          problems[#problems + 1] = path
            .. ": 'placeholder' flag must match PLACEHOLDER in the filename"
        end
      end
    end
  end

  local listed = {}
  for path in pairs(entries) do
    listed[#listed + 1] = path
  end
  table.sort(listed)
  for _, path in ipairs(listed) do
    if not on_disk[path] then
      problems[#problems + 1] = path .. ": manifest entry has no file"
    end
  end
  return problems
end

return M
