-- Enemy Armor "Bastion": wide assault tank. Full-length riveted armour
-- skirts (armour ramp) hide the tracks except at the ends, a broad square
-- turret with applique blocks, a short thick gun with a heavy mantlet.
-- The four hit stages are palette variants of the armour slot (s4 = fresh).
-- Authored facing up, left half (mirrored).
return {
  name = "bastion",
  kind = "role",
  class = "tank",
  w = 24,
  h = 24,
  mirror = true,
  frames = 3,
  rows = {
    "............", -- 0
    "............", -- 1
    "..........QW", -- 2
    "..........AS", -- 3
    ".QWWE.....AS", -- 4
    ".AWWD...NNNN", -- 5
    ".vvvvvbbNNNN", -- 6
    ".v5vv5booooo", -- 7
    ".vvvvvbooooo", -- 8
    ".vvvvvbooooo", -- 9
    ".v5vv5booooo", -- 10
    ".vvvvvbooooo", -- 11
    ".vvvvvbooooo", -- 12
    ".v5vv5booooo", -- 13
    ".vvvvvbooooo", -- 14
    ".vvvvvbbbbbb", -- 15
    ".v5vv5bb2b2b", -- 16
    ".vvvvvbbbbbb", -- 17
    ".vvvvvbb2b2b", -- 18
    ".v5vv5bbbbbb", -- 19
    ".AWWDazxxxxx", -- 20
    ".ZXXC.......", -- 21
    "............", -- 22
    "............", -- 23
  },

  regions = {
    { "armor", 1, 6, 5, 19 },
    { "armor", 7, 7, 8, 10 },
  },
  patches = {
    { 13, 10, "OO" },
    { 13, 11, "OO" },
    { 9, 8, "66" },
  },
  bevel = { b = 2, n = 4, v = 3 },
  domes = { { 12, 11, 5.6, 4.8, k = 2.2, bias = 1 }, { 14, 11, 1.2, 1.2, k = 1 } },
  height = {
    "000000000000",
    "000000000000",
    "000000000044",
    "000000000044",
    "011110000044",
    "011110003333",
    "022222223333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222233333",
    "022222222222",
    "022222222222",
    "022222222222",
    "022222222222",
    "022222222222",
    "011112222222",
    "011110000000",
    "000000000000",
    "000000000000",
  },

  tracks = {
    { x = 1, y1 = 5, y2 = 5, pattern = { "AWWD", "ASXD", "6776" } },
    { x = 1, y1 = 20, y2 = 20, pattern = { "AWWD", "ASXD", "6776" } },
  },
  anchors = { muzzle = { 12, 2 } },
  variant_order = { "s4", "s3", "s2", "s1" },
  variants = {
    s4 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor4" },
    s3 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor3" },
    s2 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor2" },
    s1 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor1" },
  },
}
