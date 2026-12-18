-- Presentation geometry in canvas pixels (TECHNICAL_DESIGN §2). Render-only:
-- src/sim must not require this file (tools/check_boundaries.lua). The
-- simulation works in units (1 tile = 256 u); src/render maps
-- px = floor(u * TILE_PX / 256).

local C = require("src.sim.terrain").CODE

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
    countryside = {
      terrain = "assets/sprites/terrain_countryside.lua",
      variant = "countryside",
      groups = {
        [C.empty] = { "leaf4", "leaf5", "gold1", "gold2" },
        [C.brick] = { "brick1", "brick2", "brick3", "brick4", "brick5" },
        [C.steel] = { "metal3", "metal4", "metal5", "steel5" },
        [C.water] = { "water1", "water2", "water3", "water4", "water5" },
        [C.forest] = { "leaf1", "leaf2", "leaf3" },
        [C.ice] = { "ice2", "ice3", "steel4", "foam" },
      },
    },
    industrial = {
      terrain = "assets/sprites/terrain_industrial.lua",
      variant = "industrial",
      fixtures = { sprite = "lamp", cap = 6, spacing = 3 * TILE_PX },
      groups = {
        [C.empty] = { "asph2", "asph3", "asph4", "metal3", "gold1", "orange" },
        [C.brick] = { "brick1", "brick2", "brick3", "brick4", "brick5" },
        [C.steel] = { "metal4", "metal5", "steel4", "steel5" },
        [C.water] = { "water1", "water2", "water3", "water4", "water5" },
        [C.forest] = { "leaf1", "leaf2", "leaf3", "leaf4", "leaf5" },
        [C.ice] = { "ice2", "ice3", "foam" },
      },
    },
    winter = {
      terrain = "assets/sprites/terrain_winter.lua",
      variant = "winter",
      groups = {
        [C.empty] = { "steel3", "steel4", "steel5" },
        [C.brick] = { "brick1", "brick2", "brick3", "brick4", "brick5" },
        [C.steel] = { "metal3", "metal4", "metal5" },
        [C.water] = { "water1", "water2", "water3", "water4", "water5" },
        [C.forest] = { "leaf1", "leaf2", "leaf3", "leaf4" },
        [C.ice] = { "ice2", "ice3", "foam" },
      },
    },
    stronghold = {
      terrain = "assets/sprites/terrain_stronghold.lua",
      variant = "stronghold",
      fixtures = {
        sprite = "brazier",
        brick = true,
        cap = 6,
        spacing = 3 * TILE_PX,
        frame_ticks = 12,
      },
      groups = {
        [C.empty] = { "asph1", "asph2", "asph3", "metal3", "gold1", "gold2" },
        [C.brick] = { "brick1", "brick2", "brick3", "brick4", "brick5" },
        [C.steel] = { "metal4", "metal5", "steel4", "steel5" },
        [C.water] = { "water1", "water2", "water3", "water4", "water5" },
        [C.forest] = { "leaf1", "leaf2", "leaf3", "leaf4", "leaf5" },
        [C.ice] = { "ice2", "ice3", "foam" },
      },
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
