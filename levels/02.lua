-- Stage 02 "Frost Line" (G4, PROVISIONAL: G7 owns the final 50 levels).
-- Original layout, drawn from scratch for Eagle Defense; not traced from any
-- reference map. All four archetypes (seeded spawn order: no `sequence`),
-- with steel, water, forest and ice, so every terrain rule meets the AI
-- (G4_PLAN §7).
return {
  id = 2,
  env = "classic",
  name = "Frost Line",
  roster = { basic = 8, fast = 5, power = 4, armor = 3 },
  map = {
    "EE..........EE..........EE",
    "EE..........EE..........EE",
    "..........................",
    "..BB..SS..BBBBBB..SS..BB..",
    "..BB..SS..BBBBBB..SS..BB..",
    "..........................",
    "FFFF..BB..........BB..FFFF",
    "FFFF..BB..........BB..FFFF",
    "FFFF..BB..WWWWWW..BB..FFFF",
    "......BB..WWWWWW..BB......",
    "SS......................SS",
    "SS..BBBB..IIIIII..BBBB..SS",
    "....BBBB..IIIIII..BBBB....",
    "..........IIIIII..........",
    "WWWW..BB..........BB..WWWW",
    "WWWW..BB..SS..SS..BB..WWWW",
    "......BB..........BB......",
    "..FF......BB..BB......FF..",
    "..FF..BBBBBB..BBBBBB..FF..",
    "..........................",
    "..BB..SS..........SS..BB..",
    "..BB......BB..BB......BB..",
    "..........................",
    "...........BBBB...........",
    "........11.BHHB.22........",
    "........11.BHHB.22........",
  },
}
