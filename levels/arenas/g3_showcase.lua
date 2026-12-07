-- G3 showcase arena (G3 plan §8.4, §18.14): the representative gameplay
-- scene of the visual vertical slice. Original layout drawn from scratch
-- for this project (not a campaign level and not traced from any reference
-- map). It uses only existing simulation features: the Classic terrain
-- types, the X test block, the G1 target and turret dummies. Data only:
-- read with the non-executing loader (src/sim/level.lua, arena profile),
-- never `require`d.
--
-- One character = 1/2 tile (2 x 2 cells):
--   .  empty   B brick   S steel   W water   F forest   I ice   X test block
--   1 / 2      player spawns (2 x 2 blocks, facing up)
-- Dummies are in half-tiles (x = column, y = row of the top-left).
--
-- Zones (rows, columns are half-tiles):
--   * the top line (rows 2-3): four target dummies, each behind its own
--     cover (rows 5-7): a brick wall with a partial row of half-tile brick
--     pieces (cols 1-4), a steel wall (cols 7-10; power shots, F7 level 3,
--     open it), a pond the shots cross (cols 14-19) and a brick wall
--     (cols 21-24); a steel pillar in the middle (cols 12-13);
--   * the turret lane (rows 10-11): the turret at the right edge fires left
--     through a forest patch (rows 9-12, cols 13-18) into a brick block
--     (cols 4-6), enemy-faction destruction;
--   * rows 12-14 are the firing line below the lane;
--   * bottom left: an ice field (rows 15-20, cols 1-6) on P1's way up;
--   * the middle: a steel pillar (cols 10-11) and a brick block (cols
--     11-14); bottom right: a pond (rows 16-19) and a brick wall;
--   * the bottom centre: the 1-tile X block (rows 24-25, cols 12-13) inside
--     a brick ring; presentation draws the HQ emblem over it as decor
--     (config/presentation.lua), it has no HQ gameplay;
--   * P1 and P2 spawn on either side of the ring.
-- Presentation skins the four target dummies (dummies 1-4) as the enemy
-- archetypes; the turret (dummy 5) keeps the neutral emplacement.
return {
  name = "g3_showcase",
  map = {
    "..........................",
    "..........................",
    "............SS............",
    "............SS............",
    "..........................",
    "..............WWWWWW......",
    ".BBBB..SSSS...WWWWWW.BBBB.",
    ".B.B...SSSS...WWWWWW.BBBB.",
    "..........................",
    ".............FFFFFF.......",
    "....BBB......FFFFFF.......",
    "....BBB......FFFFFF.......",
    ".............FFFFFF.......",
    "..........................",
    "..........................",
    ".IIIIII...SS..............",
    ".IIIIII...SS........WWWWW.",
    ".IIIIII.............WWWWW.",
    ".IIIIII.............WWWWW.",
    ".IIIIII....BBBB.....WWWWW.",
    ".IIIIII....BBBB...........",
    "..........................",
    "....BB.............BBBBBB.",
    "....BB.....BBBB....BBBBBB.",
    "........11.BXXB.22........",
    "........11.BXXB.22........",
  },
  dummies = {
    { kind = "target", x = 2, y = 2, facing = "down" },
    { kind = "target", x = 8, y = 2, facing = "down" },
    { kind = "target", x = 16, y = 2, facing = "down" },
    { kind = "target", x = 22, y = 2, facing = "down" },
    { kind = "turret", x = 24, y = 10, facing = "left" },
  },
}
