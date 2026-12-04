-- Enemy Basic "Sentinel": compact, rugged line tank. Narrow tracks, a
-- boxy hull built from separate armour panels (bow plate, side decks, rear
-- deck), a square bevelled turret with a mantlet, a commander hatch and a
-- periscope, a short gun, and twin fuel drums on the rear deck. R1 fix
-- (R1-02): turret, hatch, panel separation and detailing; shorter than
-- the Lancer, so the two stay distinct. Authored facing up, left half (mirrored).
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
    "...........W", -- 2 short gun
    "...........A", -- 3
    "...........A", -- 4
    "...........A", -- 5
    "....QWEvvvvA", -- 6 bow plate (separate panel)
    "....AWDvvvNN", -- 7 mantlet
    "....ASDannnn", -- 8 square turret
    "....676annnn", -- 9
    "....AWDannnn", -- 10
    "....ASDannnn", -- 11
    "....676annnn", -- 12
    "....AWDannnn", -- 13
    "....ASDassss", -- 14 rear deck
    "....676aooos", -- 15 twin fuel drums
    "....AWDaooos", -- 16
    "....ASDassss", -- 17
    "....676azxxx", -- 18
    "....ZXC.....", -- 19
    "............", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },

  patches = {
    { 9, 11, "oo" }, -- round commander hatch (left rear of the turret)
    { 9, 12, "oo" },
    { 14, 9, "9" }, -- periscope (right front)
    { 7, 6, "*" }, -- headlights
    { 16, 6, "*" },
  },
  bevel = { n = 4, v = 3, N = 3 },
  domes = {
    { 10, 12, 1.2, 1.2, k = 0.8 },
    { 9.5, 16, 1.5, 1.2, k = 1.2 },
    { 14.5, 16, 1.5, 1.2, k = 1.2 },
  },
  height = {
    "000000000000",
    "000000000000",
    "000000000004",
    "000000000004",
    "000000000004",
    "000000000004",
    "000011122224",
    "000011122233",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011123333",
    "000011122222",
    "000011123332",
    "000011123332",
    "000011122222",
    "000011122222",
    "000011100000",
    "000000000000",
    "000000000000",
    "000000000000",
    "000000000000",
  },

  tracks = {
    { x = 4, y1 = 7, y2 = 18, pattern = { "AWD", "ASD", "676" } },
  },
  anchors = { muzzle = { 12, 2 } },
  variant_order = { "enemy" },
  variants = {
    enemy = { body = "steel", metal = "metal", accent = "lampcool" },
  },
}
