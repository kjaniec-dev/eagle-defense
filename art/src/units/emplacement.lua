-- Turret dummy (the existing G1 turret entity): a neutral gun emplacement.
-- Octagonal bolted pad, a domed rotating mount and one barrel toward the
-- facing. Neutral greys only (it is not an enemy archetype, G3_PLAN §8.4).
-- Authored facing up, left half (mirrored); 4 directions, 1 frame.
return {
  name = "emplacement",
  kind = "role",
  class = "dummy",
  w = 24,
  h = 24,
  mirror = true,
  frames = 1,
  rows = {
    "............", -- 0
    "...........W", -- 1 barrel
    "...........A", -- 2
    "......bbbbbA", -- 3 pad
    ".....bbbbbbA", -- 4
    "....bbbbbbbA", -- 5
    "...bbb5bbbbA", -- 6 bolt
    "...bbbbbbbbA", -- 7
    "...bbbbbOOOA", -- 8 mount
    "...b5bbOOOOO", -- 9
    "...bbbbOOOOO", -- 10
    "...bbbOOOOOO", -- 11
    "...bbbOOOOOO", -- 12
    "...bbbbOOOOO", -- 13
    "...b5bbOOOOO", -- 14
    "...bbbbbOOOO", -- 15
    "...bbbbbbbbb", -- 16
    "...bbb5bbbbb", -- 17
    "....bbbbbbbb", -- 18
    ".....bbbbbbb", -- 19
    "......bbbbbb", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },
  patches = {
    { 14, 11, "%" },
  },
  bevel = { b = 4 },
  domes = { { 12, 12, 4.6, 4.6, k = 1.4, bias = 1 } },
  height = {
    "000000000000",
    "000000000003",
    "000000000003",
    "000000111113",
    "000001111113",
    "000011111113",
    "000111111113",
    "000111111113",
    "000111112223",
    "000111122222",
    "000111122222",
    "000111222222",
    "000111222222",
    "000111122222",
    "000111122222",
    "000111112222",
    "000111111111",
    "000111111111",
    "000011111111",
    "000001111111",
    "000000111111",
    "000000000000",
    "000000000000",
    "000000000000",
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "neutral" },
  variants = {
    neutral = { body = "metal", metal = "metal", accent = "lampcool" },
  },
}
