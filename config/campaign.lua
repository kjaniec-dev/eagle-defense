-- The campaign catalog (G5_PLAN §4.2, §6.1; G7_PLAN §2.3). Data only;
-- src/sim/campaign.lua reads and checks it and tools/validate_levels.lua
-- checks the level files against it.
--   version   campaign content version (campaign v1); sim.step never reads it
--   stages    the progression order (levels/NN.lua). Stage N is position N.
--             It lists only the stages that exist: G7-C extends it, and the
--             completeness rule (all 50) is switched on in G7-F
--   target    the final number of stages
--   chapters  five environments of ten stages, in the approved order. The
--             runtime environment comes from each level file; this table
--             validates it
return {
  version = 1,
  stages = {
    1,
    2,
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    18,
    19,
    20,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
    29,
    30,
    31,
    32,
    33,
    34,
    35,
    36,
    37,
    38,
    39,
    40,
    41,
    42,
    43,
    44,
    45,
    46,
    47,
    48,
    49,
    50,
  },
  target = 50,
  chapters = {
    { env = "classic", first = 1, last = 10 },
    { env = "countryside", first = 11, last = 20 },
    { env = "industrial", first = 21, last = 30 },
    { env = "winter", first = 31, last = 40 },
    { env = "stronghold", first = 41, last = 50 },
  },
}
