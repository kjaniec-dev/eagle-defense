-- The rules-profile registry (G5_PLAN §4.1, G6_PLAN §6). `rules` names the version
-- of the campaign rules a world runs under: 1 is the frozen G4 behaviour, 2 is
-- G5, 3 is G6 (rules 2 plus the friendly-fire stun).
--
-- Capability predicates (has_progression, has_stun) say what a profile does;
-- the exact profile number is still what a replay header, the state hash, the
-- tuning id and fixture selection use (G6 C4). No caller compares with a literal.
-- Every entry point (world.new, replay.check/run, tuning.id, --rules=) calls
-- resolve; none re-implements the check, and nothing ever falls back to a
-- "closest" profile.

local M = {}

M.SUPPORTED = { 1, 2, 3 }
M.DEFAULT = 1 -- a world or replay with no `rules` (the frozen G4 behaviour)
M.LIVE = 3 -- the live campaign default of the app (G6, D1); old profiles are opt-in

-- True when the profile runs the G5 progression (lives, scoring, power-ups, the
-- campaign session): rules 2 and every later profile. `r` is a resolved
-- profile number; nil (no profile, an arena) has none.
function M.has_progression(r)
  return r ~= nil and r >= 2
end

-- True when a friendly bullet stuns the partner (G6): rules 3 and later.
function M.has_stun(r)
  return r ~= nil and r >= 3
end

-- nil -> DEFAULT; a supported integer -> itself; anything else (0, 4, 2.5,
-- "3", true, -1, huge, NaN) -> nil and an error message.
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
