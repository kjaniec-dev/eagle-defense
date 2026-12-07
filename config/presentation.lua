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

  -- Showcase skins (G3 plan §8.4, §18.14): arena name -> dummy index (the
  -- 1-based position in the level's `dummies` list) -> the R1 units sprite
  -- and variant drawn for that target dummy. Pure presentation: the sim,
  -- its dummies and their hit counting are untouched. Only target dummies
  -- may be skinned (src/render/presentation.lua refuses anything else), so
  -- the turret keeps the neutral emplacement and players are never skinned.
  -- Bastion shows its fresh stage s1 only: armor hit stages would imply
  -- armor gameplay, so they appear on review sheets, never in play.
  SKINS = {
    g3_showcase = {
      { sprite = "sentinel", variant = "enemy" },
      { sprite = "wasp", variant = "enemy" },
      { sprite = "hammer", variant = "enemy" },
      { sprite = "bastion", variant = "s1" },
    },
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
