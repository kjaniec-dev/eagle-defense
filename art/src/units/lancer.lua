-- P1/P2 "Lancer" (player medium tank): broad hull with an arrowhead nose
-- and headlights, round cast turret with a commander cupola, long gun with
-- a two-baffle muzzle brake, stowage bin, louvred engine deck. R1 fix
-- (R1-01): the hull is 12 px wide (narrow 3 px tracks keep the 18 px
-- footprint), and the brake baffles stand clear of the nose. Authored facing up, left half only (mirrored). Legend:
-- tools/lib/spritec.lua. Heights: 1 track, 2 hull, 3 turret, 4 gun.
return {
  name = "lancer",
  kind = "role",
  class = "tank",
  w = 24,
  h = 24,
  mirror = true,
  frames = 3,
  rows = {
    "............", -- 0
    "..........QW", -- 1 muzzle brake, front baffle
    "...........A", -- 2
    "..........QW", -- 3 rear baffle
    "...........A", -- 4
    "..........qA", -- 5 arrowhead nose
    "...QWE...qwA", -- 6
    "...AWD..qwwA", -- 7
    "...ASD.q+wwA", -- 8 headlight
    "...676qwwwwA", -- 9
    "...AWDassooo", -- 10 turret
    "...ASDasoooo", -- 11
    "...676asoooo", -- 12
    "...AWDasoooo", -- 13
    "...ASDasoooo", -- 14
    "...676asoooo", -- 15
    "...AWDasoooo", -- 16
    "...ASDa7sooo", -- 17 stowage bin
    "...676a7ssoo", -- 18
    "...AWDas3111", -- 19 engine deck louvres
    "...ASDas3111", -- 20
    "...ZXCzxxxxx", -- 21
    "............", -- 22
    "............", -- 23
  },

  -- commander cupola (right, rear of the turret)
  patches = {
    { 13, 14, "Q8" },
    { 13, 15, "8C" },
  },
  domes = { { 12, 14, 4.4, 4.6, k = 1.2 } },
  height = {
    "000000000000",
    "000000000044",
    "000000000004",
    "000000000044",
    "000000000004",
    "000000000024",
    "000111000224",
    "000111002224",
    "000111022224",
    "000111222224",
    "000111222333",
    "000111223333",
    "000111223333",
    "000111223333",
    "000111223333",
    "000111223333",
    "000111223333",
    "000111232333",
    "000111232233",
    "000111222222",
    "000111222222",
    "000111222222",
    "000000000000",
    "000000000000",
  },

  tracks = {
    { x = 3, y1 = 7, y2 = 20, pattern = { "AWD", "ASD", "676" } },
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "p1", "p2" },
  variants = {
    p1 = { body = "gold", metal = "metal", accent = "lampwarm" },
    p2 = { body = "teal", metal = "metal", accent = "lampwarm" },
  },
}
