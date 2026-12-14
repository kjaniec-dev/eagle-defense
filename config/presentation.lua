-- Presentation geometry in canvas pixels (TECHNICAL_DESIGN §2). Render-only:
-- src/sim must not require this file (tools/check_boundaries.lua). The
-- simulation works in units (1 tile = 256 u); src/render maps
-- px = floor(u * TILE_PX / 256).

local TILE_PX = 24
local FIELD_TILES = 13
local FIELD_PX = TILE_PX * FIELD_TILES -- 312

return {
  CANVAS_W = 640,
  CANVAS_H = 360,
  TILE_PX = TILE_PX,
  FIELD_TILES = FIELD_TILES,
  FIELD_PX = FIELD_PX,
  FIELD_X = (640 - FIELD_PX) / 2, -- 164
  FIELD_Y = (360 - FIELD_PX) / 2, -- 24

  -- Only environments with their own atlas need an entry. Development
  -- previews of unbuilt environments use the complete Classic profile.
  ENVIRONMENTS = {
    classic = {
      terrain = "assets/sprites/terrain.lua",
      variant = "classic",
      lut = "assets/sprites/light_lut.png",
    },
  },

  -- Showcase skins (G3 plan §8.4, §18.14): arena name -> dummy index (the
  -- 1-based position in the level's `dummies` list) -> the R1 units sprite
  -- and variant drawn for that target dummy. Pure presentation: the sim,
  -- its dummies and their hit counting are untouched. Only target dummies
  -- may be skinned (src/render/presentation.lua refuses anything else), so
  -- the turret keeps the neutral emplacement and players are never skinned.
  -- Bastion shows its fresh stage: s4 in the units atlas (G4_PLAN §8,
  -- §15.4 correction; G3 drew s1, the one-hit-left stage, by mistake). The
  -- other stages are the armor hit stages of G4 enemies (ARMOR_STAGES).
  SKINS = {
    g3_showcase = {
      { sprite = "sentinel", variant = "enemy" },
      { sprite = "wasp", variant = "enemy" },
      { sprite = "hammer", variant = "enemy" },
      { sprite = "bastion", variant = "s4" },
    },
  },

  -- G4 enemies (G4_PLAN §8, §15.4): archetype -> R1 units sprite. Every
  -- enemy draws the "enemy" variant, except Bastion, whose variant is its
  -- hit-point stage.
  ENEMY_SPRITES = {
    basic = "sentinel",
    fast = "wasp",
    power = "hammer",
    armor = "bastion",
  },
  -- Bastion hit points -> armor stage variant (s4 fresh .. s1 one hit left).
  ARMOR_STAGES = { [4] = "s4", [3] = "s3", [2] = "s2", [1] = "s1" },
  -- Enemy projectile skin by the shooter's archetype (C3: never derived
  -- from the bullet's speed or steel power): Hammer fires the "power"
  -- projectile, every other enemy the "enemy" one.
  ENEMY_BULLETS = {
    basic = "enemy",
    fast = "enemy",
    power = "power",
    armor = "enemy",
  },

  -- Decor (G3 plan §8.3, decision G3-D2): arena name -> sprites drawn over
  -- the battlefield at a half-tile position (col, row: the top-left of a
  -- 1-tile box). The HQ emblem sits on the showcase's X test block; it is
  -- art only (no HQ events, damage or game over). The X block keeps its sim
  -- behaviour: it blocks tanks and bullets and never breaks.
  DECOR = {
    g3_showcase = {
      { sprite = "hq", variant = "intact", col = 12, row = 24 },
    },
  },
}
