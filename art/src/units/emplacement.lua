-- Turret dummy (the existing G1 turret entity): a neutral gun emplacement.
-- Octagonal pad (outer rim + inner deck plate with anchor bolts), a
-- bevelled traverse ring around a domed mount with a sight lens and a gear
-- housing, and one barrel with a recoil sleeve and a muzzle ring toward the
-- facing. R1 fix (R1-07): barrel, mount and base detail. Neutral greys only (it is not an enemy archetype, G3_PLAN §8.4).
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
    "..........QW", -- 1 muzzle ring
    "...........A", -- 2 barrel
    "...........A", -- 3
    "......bbbbbA", -- 4 octagonal pad: outer rim
    ".....bbbbbbA", -- 5
    "....bbnnnnnA", -- 6
    "...bbnnnNNNA", -- 7 traverse ring
    "...bnnnNooQW", -- 8 recoil sleeve on the domed mount
    "...bnnNoooZX", -- 9
    "...bnnNooooA", -- 10 barrel over the mount to its trunnion
    "...bnnNooooA", -- 11
    "...bnnNooooo", -- 12
    "...bnnNooooo", -- 13
    "...bnnNooooo", -- 14
    "...bnnnNoooo", -- 15
    "...bbnnnNNNN", -- 16
    "....bbnnnnnn", -- 17
    "....bbbbbbbb", -- 18
    ".....bbbbbbb", -- 19
    "......bbbbbb", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },
  patches = {
    { 6, 8, "5" }, -- anchor bolts on the deck plate
    { 17, 8, "5" },
    { 6, 15, "5" },
    { 17, 15, "5" },
    { 14, 11, "%" }, -- sight lens
  },
  bevel = { b = 3, n = 4, N = 3 },
  domes = { { 12, 12, 4.4, 4.4, k = 1.4 } },
  height = {
    "000000000000",
    "000000000033",
    "000000000003",
    "000000000003",
    "000000111113",
    "000001111113",
    "000011111113",
    "000111112223",
    "000111122233",
    "000111222233",
    "000111222223",
    "000111222223",
    "000111222222",
    "000111222222",
    "000111222222",
    "000111122222",
    "000111112222",
    "000011111111",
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
    neutral = { body = "neutral", metal = "metal", accent = "lampcool" },
  },
}
