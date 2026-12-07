-- Enemy Fast "Wasp": light 4x4 scout car. Four exposed wheels on axles
-- under separate wheel-arch fenders, a wedge bonnet with a headlight, the
-- driver's vision slit, a crew cab with a small ball turret and a thin gun,
-- and a louvred rear engine deck. R1 fix (R1-03): the large flat hull plate
-- is replaced by bonnet, cab, arches and engine deck panels.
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
    "...........W", -- 1 thin gun
    "...........A", -- 2
    "...........A", -- 3
    ".........nnA", -- 4 wedge nose / bonnet
    ".QWE....nnnA", -- 5 front wheel
    ".ASD...v*nnA", -- 6 front wheel arch, headlight
    ".6S677vvnnnA", -- 7 axle
    ".ASD..vvn77A", -- 8 driver's vision slit
    ".ZXC..vbbooo", -- 9 crew cab with the ball turret
    "......bbbooo", -- 10
    "......bbbooo", -- 11
    "......bbbooo", -- 12
    "......bbbboo", -- 13
    ".QWE..vvnnnn", -- 14 rear wheel arch, engine deck
    ".ASD..vvn2n2", -- 15 louvres
    ".6S677vvnnnn", -- 16 axle
    ".ASD..vvn2n2", -- 17
    ".ZXC..vvnnnn", -- 18
    "......nnnnnn", -- 19
    "............", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },
  bevel = { b = 2, n = 4, v = 3 },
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
