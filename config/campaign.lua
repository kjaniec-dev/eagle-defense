-- The campaign order (G5_PLAN §4.2, §6.1): the stage ids a session plays, in
-- order (levels/NN.lua). Data only; src/sim/campaign.lua reads it and
-- tools/validate_levels.lua checks that every entry exists. G7 extends the
-- list to the 50 stages; `target` is that final count.
return {
  stages = { 1, 2 },
  target = 50,
}
