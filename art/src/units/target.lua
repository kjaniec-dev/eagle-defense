-- Target dummy (the existing G1 target entity): a practice target on a
-- steel skid. Round ivory/slate bullseye plate (no red: red-white is the
-- power-up carrier signal), bolted skid rails. Static: one image, no
-- facing. Authored as the left half (mirrored).
return {
  name = "target",
  kind = "role",
  class = "dummy",
  w = 24,
  h = 24,
  mirror = true,
  frames = 1,
  dirs = false,
  rows = {
    "............", -- 0
    "............", -- 1
    "............", -- 2
    "..BBBBBBBBBB", -- 3
    "..BB.......o", -- 4
    "..BB....oooo", -- 5
    "..BB...oooo2", -- 6
    "..BB..ooo22o", -- 7
    "..BB.ooo2ooo", -- 8
    "..BB.oo2oooo", -- 9
    "..BB.oo2oo11", -- 10
    "..BBoo2ooo1o", -- 11
    "..BBoo2ooo1o", -- 12
    "..BB.oo2oo11", -- 13
    "..BB.oo2oooo", -- 14
    "..BB.ooo2ooo", -- 15
    "..BB..ooo22o", -- 16
    "..BB...oooo2", -- 17
    "..BB....oooo", -- 18
    "..BB.......o", -- 19
    "..BBBBBBBBBB", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },

  bevel = { B = 2 },
  domes = { { 12, 12, 7.6, 7.6, k = 1.6, bias = 1 } },
  height = {
    "000000000000",
    "000000000000",
    "000000000000",
    "001111111111",
    "001100000002",
    "001100002222",
    "001100022222",
    "001100222222",
    "001102222222",
    "001102222222",
    "001102222222",
    "001122222222",
    "001122222222",
    "001102222222",
    "001102222222",
    "001102222222",
    "001100222222",
    "001100022222",
    "001100002222",
    "001100000002",
    "001111111111",
    "000000000000",
    "000000000000",
    "000000000000",
  },

  variant_order = { "neutral" },
  variants = {
    neutral = { body = "ivory", metal = "darkmetal", accent = "lampcool" },
  },
}
