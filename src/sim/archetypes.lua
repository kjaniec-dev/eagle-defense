-- Enemy archetypes (G4_PLAN §15.4, decisions G4-D1, C3; GAME_DESIGN §4.4).
-- Contract constants, like src/sim/units.lua: the names, their order (the
-- roster order of level files and of the per-archetype tuning lists), the
-- hash codes, the `sequence` characters and which archetype fires fast
-- bullets. The numbers (speed, hit points, fire chance) are tuning
-- (config/tuning.lua). Presentation (sprites, bullet skins) lives in
-- config/presentation.lua and is never read here.

local M = {}

-- Roster order: level `roster` keys, tuning list index, base order of the
-- seeded shuffle.
M.ORDER = { "basic", "fast", "power", "armor" }

M.INDEX = {} -- name -> 1..4 (tuning list index)
for i, name in ipairs(M.ORDER) do
  M.INDEX[name] = i
end

-- Stable integer codes for the state hash (equal to the index).
M.CODE = M.INDEX

-- Level `sequence` characters (G4-D5).
M.CHAR = { B = "basic", F = "fast", P = "power", A = "armor" }

-- Power (DOC): fast bullets. No enemy bullet ever breaks steel (C3): the
-- `power` flag of a bullet is a player upgrade only.
M.FAST_BULLETS = { power = true }

return M
