-- Enemy Basic "Sentinel": compact, rugged line tank. Narrow tracks, boxy
-- hull with side stowage bins, square bevelled turret, short gun, twin fuel
-- drums on the rear deck. Authored facing up, left half (mirrored).
return {
  name = "sentinel",
  kind = "role",
  class = "tank",
  w = 24,
  h = 24,
  mirror = true,
  frames = 3,
  rows = {
    "............", -- 0
    "............", -- 1
    "...........W", -- 2
    "...........A", -- 3
    "...........A", -- 4
    "....QWE....A", -- 5
    "....AWDbbbNN", -- 6
    "....ASDbbbNN", -- 7
    "....676boooo", -- 8
    "....AWDboooo", -- 9
    "....ASDboooo", -- 10
    "....676boooo", -- 11
    "....AWDboooo", -- 12
    "....ASDboooo", -- 13
    "....676boooo", -- 14
    "....AWDbbbbb", -- 15
    "....ASDbOObb", -- 16
    "....676bOObb", -- 17
    "....AWDbbbbb", -- 18
    "....ASDbb2b2", -- 19
    "....ZXC.....", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },

  patches = {
    { 13, 11, "Q8" },
    { 13, 12, "8C" },
    { 9, 9, "66" },
    { 7, 6, "*" },
    { 16, 6, "*" },
  },
  bevel = { b = 2, n = 4 },
  domes = {
    { 12, 11.5, 5.2, 4.6, k = 2.2, bias = 1 },
    { 9, 17, 1.1, 1.1, k = 1 },
    { 15, 17, 1.1, 1.1, k = 1 },
  },
  height = {
    "000000000000",
    "000000000000",
    "000000000004",
    "000000000004",
    "000000000004",
    "000011100004",
    "000011122233",
    "000011122233",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011122222",
    "000011123322",
    "000011123322",
    "000011122222",
    "000011122222",
    "000011100000",
    "000000000000",
    "000000000000",
    "000000000000",
  },

  tracks = {
    { x = 4, y1 = 6, y2 = 19, pattern = { "AWD", "ASD", "676" } },
  },
  anchors = { muzzle = { 12, 2 } },
  variant_order = { "enemy" },
  variants = {
    enemy = { body = "steel", metal = "metal", accent = "lampcool" },
  },
}
