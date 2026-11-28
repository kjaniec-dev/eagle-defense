-- Enemy Power "Hammer": heavy gun tank. Full-width heavy hull with wide
-- tracks, a big angular turret set far back (mantlet, vision blocks,
-- hatches, bustle), and a very long gun with a bore evacuator ending in a
-- blunt 6 px "hammer-head" muzzle block. R1 fix (R1-04): heavier hull,
-- more substantial cannon, clearer rear turret. Authored facing up, left half (mirrored).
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
    ".........QWW", -- 1 blunt "hammer-head" muzzle block
    ".........ZXX", -- 2
    "...........A", -- 3 long heavy gun
    "...........A", -- 4
    "..........QW", -- 5 bore evacuator
    "..........ZX", -- 6
    "...........A", -- 7
    "...........A", -- 8
    ".QWWEqwwwwwA", -- 9 short sloped glacis
    ".AWWDawwwwwA", -- 10
    ".ASXDasss.NN", -- 11 mantlet
    ".6776asssnNN", -- 12 big angular turret, set far back (chamfered front)
    ".AWWDassnnnn", -- 13
    ".ASXDassnnnn", -- 14
    ".6776assnnnn", -- 15
    ".AWWDassnnnn", -- 16
    ".ASXDassnnnn", -- 17
    ".6776assnnnn", -- 18
    ".AWWDassnnnn", -- 19 turret bustle
    ".ASXDasbbbbb", -- 20 rear deck
    ".6776as2b2b2", -- 21 exhaust grille
    ".ZXXCzxxxxxx", -- 22
    "............", -- 23
  },
  patches = {
    { 9, 11, "s" }, -- (the mirrored '.' of row 11 is deck)
    { 14, 11, "s" },
    { 14, 16, "OO" }, -- commander cupola (right rear)
    { 14, 17, "OO" },
    { 9, 15, "7" }, -- loader hatch (left)
    { 9, 16, "7" },
    { 7, 13, "7" }, -- spare track links on the left fender
    { 7, 15, "7" },
    { 7, 17, "7" },
  },
  bevel = { b = 2, n = 4, N = 3 },
  domes = { { 15, 17, 1.2, 1.2, k = 1 } },
  height = {
    "000000000000",
    "000000000444",
    "000000000444",
    "000000000004",
    "000000000004",
    "000000000044",
    "000000000044",
    "000000000004",
    "000000000004",
    "011112222224",
    "011112222224",
    "011112222233",
    "011112222333",
    "011112223333",
    "011112223333",
    "011112223333",
    "011112223333",
    "011112223333",
    "011112223333",
    "011112223333",
    "011112222222",
    "011112222222",
    "011112222222",
    "000000000000",
  },
  tracks = {
    { x = 1, y1 = 10, y2 = 21, pattern = { "AWWD", "ASXD", "6776" } },
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "enemy" },
  variants = {
    enemy = { body = "steel", metal = "metal", accent = "lampcool" },
  },
}
