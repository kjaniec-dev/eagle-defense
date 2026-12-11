-- The rules-profile registry (G5_PLAN §4.1). `rules` names the version of the
-- campaign rules a world runs under: 1 is the frozen G4 behaviour, 2 is G5.
-- Every entry point (world.new, replay.check/run, tuning.id, --rules=) calls
-- resolve; none re-implements the check, and nothing ever falls back to a
-- "closest" profile.

local M = {}

M.SUPPORTED = { 1, 2 }
M.DEFAULT = 1

-- nil -> DEFAULT; a supported integer -> itself; anything else (0, 3, 2.5,
-- "2", true, -1, huge, NaN) -> nil and an error message.
function M.resolve(v)
  if v == nil then
    return M.DEFAULT
  end
  if type(v) == "number" then
    for _, s in ipairs(M.SUPPORTED) do
      if v == s then
        return v
      end
    end
  end
  local shown = type(v) == "string" and ("%q"):format(v) or tostring(v)
  local names = {}
  for i, s in ipairs(M.SUPPORTED) do
    names[i] = tostring(s)
  end
  return nil,
    ("unsupported rules profile %s (supported: %s)"):format(shown, table.concat(names, ", "))
end

return M
