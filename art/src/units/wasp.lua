-- Enemy Fast "Wasp": light 4x4 scout car. Wedge nose, four exposed wheels,
-- slim body, small ball turret with a thin gun, rear spare wheel.
-- Authored facing up, left half (mirrored). Wheels animate via tread rows.
return {
  name = "wasp",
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
    ".........bbA", -- 4
    ".QWE....bbbA", -- 5
    ".ASD...b*bbA", -- 6
    ".6S677bbbbbA", -- 7
    ".ASD..bbbooA", -- 8
    ".ZXC..bboooo", -- 9
    "......bboooo", -- 10
    "......bboooo", -- 11
    "......bboooo", -- 12
    "......bbbooo", -- 13
    ".QWE..bbbbbb", -- 14
    ".ASD..b2b2b2", -- 15
    ".6S677bbbbbb", -- 16
    ".ASD..b2b2b2", -- 17
    ".ZXC..bbbbbb", -- 18
    "......bbbbbb", -- 19
    "............", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },
  patches = {
    { 9, 7, "766667" },
    { 10, 5, "2222" },
  },
  bevel = { b = 2 },
  domes = { { 12, 11, 3.5, 3.5, k = 1.2 } },
  height = {
    "000000000000",
    "000000000004",
    "000000000004",
    "000000000004",
    "000000000224",
    "011100002224",
    "011100022224",
    "011111222224",
    "011100222334",
    "011100223333",
    "000000223333",
    "000000223333",
    "000000223333",
    "000000222333",
    "011100222222",
    "011100222222",
    "011111222222",
    "011100222222",
    "011100222222",
    "000000222222",
    "000000000000",
    "000000000000",
    "000000000000",
    "000000000000",
  },
  tracks = {
    { x = 1, y1 = 6, y2 = 8, pattern = { "A8D", "6S6", "ASD" } },
    { x = 1, y1 = 15, y2 = 17, pattern = { "A8D", "6S6", "ASD" } },
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "enemy" },
  variants = {
    enemy = { body = "steel", metal = "metal", accent = "lampcool" },
  },
}
