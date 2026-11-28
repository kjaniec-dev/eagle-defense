-- Enemy Power "Hammer": heavy gun tank. Very long gun with a bore
-- evacuator, big angular turret set far back with a rear bustle, short
-- hull nose. Authored facing up, left half (mirrored).
return {
  name = "hammer",
  kind = "role",
  class = "tank",
  w = 24,
  h = 24,
  mirror = true,
  frames = 3,
  rows = {
    "............", -- 0
    "...........W", -- 1
    "...........A", -- 2
    "...........A", -- 3
    "..........QA", -- 4
    "..........AS", -- 5
    "..........ZX", -- 6
    "...QWWE....A", -- 7
    "...AWWDbbbbA", -- 8
    "...ASXDbbbbA", -- 9
    "...6776bbbNN", -- 10
    "...AWWDbboNN", -- 11
    "...ASXDboooo", -- 12
    "...6776boooo", -- 13
    "...AWWDboooo", -- 14
    "...ASXDboooo", -- 15
    "...6776boooo", -- 16
    "...AWWDboooo", -- 17
    "...ASXDboooo", -- 18
    "...6776bbooo", -- 19
    "...AWWDbb2b2", -- 20
    "...ASXDbbbbb", -- 21
    "...ZXXC.....", -- 22
    "............", -- 23
  },
  patches = {
    { 13, 15, "Q8" },
    { 13, 16, "8C" },
    { 9, 17, "77" },
    { 8, 9, "S7S7" },
    { 12, 9, "S7S7" },
  },
  bevel = { b = 2, n = 4 },
  domes = { { 12, 15.5, 4.8, 5.2, k = 2.2, bias = 1 } },
  height = {
    "000000000000",
    "000000000004",
    "000000000004",
    "000000000004",
    "000000000044",
    "000000000044",
    "000000000044",
    "000111100004",
    "000111122224",
    "000111122224",
    "000111122233",
    "000111122333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111122333",
    "000111122222",
    "000111122222",
    "000111100000",
    "000000000000",
  },
  tracks = {
    { x = 3, y1 = 8, y2 = 21, pattern = { "AWWD", "ASXD", "6776" } },
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "enemy" },
  variants = {
    enemy = { body = "steel", metal = "metal", accent = "lampcool" },
  },
}
