-- P1/P2 "Lancer" (player medium tank): arrowhead glacis, round cast turret
-- with a commander cupola, long gun with a muzzle brake, louvred engine
-- deck. Authored facing up, left half only (mirrored). Legend:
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
    "..........QW", -- 1
    "..........7S", -- 2
    "...QWWE...ZX", -- 3
    "...AWWD....A", -- 4
    "...ASXD..qwA", -- 5
    "...6776.qwwA", -- 6
    "...AWWDq+wwA", -- 7
    "...ASXDass3A", -- 8
    "...6776as3oA", -- 9
    "...AWWDasooo", -- 10
    "...ASXDaoooo", -- 11
    "...6776aoooo", -- 12
    "...AWWDaoooo", -- 13
    "...ASXDaoooo", -- 14
    "...6776asooo", -- 15
    "...AWWDas3oo", -- 16
    "...ASXDa3111", -- 17
    "...6776a3333", -- 18
    "...AWWDa3111", -- 19
    "...ZXXCz6xxx", -- 20
    "............", -- 21
    "............", -- 22
    "............", -- 23
  },

  -- commander cupola (right, rear of the turret)
  patches = {
    { 13, 12, "Q8" },
    { 13, 13, "8C" },
  },
  domes = { { 12, 12.75, 4, 4, k = 1.2 } },
  height = {
    "000000000000",
    "000000000044",
    "000000000044",
    "000111100044",
    "000111100004",
    "000111100224",
    "000111102224",
    "000111122224",
    "000111122224",
    "000111122334",
    "000111122333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111123333",
    "000111122333",
    "000111122233",
    "000111122222",
    "000111122222",
    "000111122222",
    "000111122222",
    "000000000000",
    "000000000000",
    "000000000000",
  },

  tracks = {
    { x = 3, y1 = 4, y2 = 19, pattern = { "AWWD", "ASXD", "6776" } },
  },
  anchors = { muzzle = { 12, 1 } },
  variant_order = { "p1", "p2" },
  variants = {
    p1 = { body = "gold", metal = "metal", accent = "lampwarm" },
    p2 = { body = "teal", metal = "metal", accent = "lampwarm" },
  },
}
