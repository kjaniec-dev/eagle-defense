-- The frozen goldens (G7_PLAN §2.7, clarification F2): the replay fixtures
-- listed in the two sha256 manifests. No tool may rewrite one, so every
-- fixture-writing tool opens its output through open_write. Matching is by
-- file name. Run from the repository root; a missing manifest is an error
-- (the guard never fails open).

local M = {}

local MANIFESTS = { "tests/fixtures/replays.sha256.lua", "tests/fixtures/replays_g6.sha256.lua" }

local names = {}
for _, path in ipairs(MANIFESTS) do
  for name in pairs(assert(loadfile(path))()) do
    names[name] = true
  end
end

function M.is_frozen(path)
  local name = path:match("([^/\\]+)%.lua$")
  return name ~= nil and names[name] == true
end

-- io.open(path, "wb"), except for a frozen golden: nil and a message.
function M.open_write(path)
  if M.is_frozen(path) then
    return nil, path .. ": refusing to write a frozen golden (G7_PLAN §2.7)"
  end
  return io.open(path, "wb")
end

return M
