-- Stage 01 "Opening Gate" (G4, PROVISIONAL: G7 owns the final 50 levels).
-- Original layout, drawn from scratch for Eagle Defense; not traced from any
-- reference map. Basic- and Fast-heavy roster in a fixed spawn order
-- (`sequence`), a simple brick layout (G4_PLAN §7).
return {
  id = 1,
  env = "classic",
  name = "Opening Gate",
  roster = { basic = 12, fast = 6, power = 2, armor = 0 },
  sequence = "BBFBBFBFPBBFBBFBBPFB",
  map = {
    "EE..........EE..........EE",
    "EE..........EE..........EE",
    "..........................",
    "..BBBB..BB......BB..BBBB..",
    "..BBBB..BB......BB..BBBB..",
    "..........BBBBBB..........",
    "..........BBBBBB..........",
    "BB....BB..........BB....BB",
    "BB....BB..........BB....BB",
    "......BB..BB..BB..BB......",
    "......BB..BB..BB..BB......",
    "..BB......BB..BB......BB..",
    "..BB......BB..BB......BB..",
    "..BB..BBBB......BBBB..BB..",
    "..BB..BBBB......BBBB..BB..",
    "..........................",
    "BBBB....BB..BB..BB....BBBB",
    "BBBB....BB..BB..BB....BBBB",
    "..........................",
    "....BB..............BB....",
    "....BB..BBBBBBBBBB..BB....",
    "....BB..............BB....",
    "..........................",
    "...........BBBB...........",
    "........11.BHHB.22........",
    "........11.BHHB.22........",
  },
}
