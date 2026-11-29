-- Classic environment terrain (G3 R2). Data only: read with
-- src/core/serialize.decode by tools/lib/artbuild.lua, never executed.
-- Each entry names a deterministic generator in tools/lib/artgen/terrain.lua
-- and its parameters; `love tools/build_sprites` renders them into the
-- terrain atlas (assets/sprites/terrain.png + terrain.lua).
--
-- Field textures (312 x 312) are sampled per 6 x 6 cell at the cell's
-- absolute position (G3_PLAN §6); overlays are picked per cell by
-- src/render/terrain_plan.lua from its neighbour masks.
return {
  name = "terrain",
  kind = "genset",
  class = "terrain",
  sprites = {
    {
      name = "ground",
      gen = "terrain.ground",
      w = 312,
      h = 312,
      seed = 1100,
      patches = 6,
      stains = 5,
      cracks = 14,
      grates = 3,
      manholes = 2,
      pebbles = 70,
    },
    { name = "brick", gen = "terrain.brick", w = 312, h = 312, seed = 1200 },
    { name = "brick_edge", gen = "terrain.brick_edge", w = 6, h = 6, seed = 1210 },
    { name = "brick_chip", gen = "terrain.brick_chip", w = 6, h = 6, seed = 1220, frames = 3 },
    {
      name = "shadow",
      gen = "terrain.shadow",
      w = 6,
      h = 6,
      surfaces = {
        { name = "ground", color = "asph1" },
        { name = "ice", color = "ice2" },
      },
    },
    { name = "steel", gen = "terrain.steel", w = 12, h = 12, seed = 1300, frames = 4 },
    { name = "steel_scar", gen = "terrain.steel_scar", w = 6, h = 6, seed = 1310 },
    { name = "block", gen = "terrain.block", w = 24, h = 24, seed = 1400, frames = 4 },
    { name = "block_band", gen = "terrain.block_band", w = 6, h = 6, seed = 1410 },
    { name = "water", gen = "terrain.water", w = 96, h = 96, seed = 1500, frames = 8 },
    { name = "shore", gen = "terrain.shore", w = 6, h = 6, seed = 1510, frames = 4 },
    { name = "ice", gen = "terrain.ice", w = 312, h = 312, seed = 1600, cracks = 12 },
    { name = "ice_edge", gen = "terrain.ice_edge", w = 6, h = 6, seed = 1610 },
    { name = "glint", gen = "terrain.glint", w = 5, h = 5, seed = 1620, frames = 5 },
    { name = "forest", gen = "terrain.forest", w = 312, h = 312, seed = 1700 },
    {
      name = "forest_band_n",
      gen = "terrain.forest_band",
      side = "n",
      w = 6,
      h = 2,
      seed = 1710,
      frames = 4,
    },
    {
      name = "forest_band_s",
      gen = "terrain.forest_band",
      side = "s",
      w = 6,
      h = 2,
      seed = 1710,
      frames = 4,
    },
    {
      name = "forest_band_w",
      gen = "terrain.forest_band",
      side = "w",
      w = 2,
      h = 6,
      seed = 1710,
      frames = 4,
    },
    {
      name = "forest_band_e",
      gen = "terrain.forest_band",
      side = "e",
      w = 2,
      h = 6,
      seed = 1710,
      frames = 4,
    },
    {
      name = "rubble",
      gen = "terrain.rubble",
      class = "decal",
      w = 6,
      h = 6,
      seed = 1800,
      variants = 4,
      stages = 3,
    },
    {
      name = "scorch",
      gen = "terrain.scorch",
      class = "decal",
      w = 24,
      h = 24,
      seed = 1810,
      variants = 2,
      stages = 3,
    },
  },
}
