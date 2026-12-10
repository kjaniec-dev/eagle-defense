-- Power-up contract constants (G5_PLAN §4.2, §5.5.3): the six kinds, their
-- order (the order of the item stream's kind draw) and their hash codes.
-- Like archetypes.lua, names and codes are contract; durations and scores
-- are tuning. Placement and effects arrive with G5 WP3.

local M = {}

M.KINDS = { "star", "grenade", "helmet", "clock", "shovel", "tank" }

M.INDEX = {} -- name -> 1..6
for i, name in ipairs(M.KINDS) do
  M.INDEX[name] = i
end

-- Stable integer codes for the state hash (equal to the index).
M.CODE = M.INDEX

-- A drop script (replay header `item_kinds`, --powerups) forces the kinds
-- of at most this many drops per stage (three carriers per stage).
M.MAX_FORCED = 3

return M
