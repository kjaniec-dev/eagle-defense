-- Machine-readable asset provenance. Parsed by tools/check_assets.lua with
-- the data-only parser (no code execution). One entry per file under assets/:
--   ["assets/sprites/x.png"] = {
--     author = "...", license = "...", source = "...", tool = "...",
--     placeholder = false,  -- must be true iff the filename contains PLACEHOLDER
--   },
return {
  files = {
    ["assets/sprites/units.png"] = {
      author = "AI agent (Claude, Anthropic), source-defined pixel art; owner art review G3 R1",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/units/*.lua, art/src/materials.lua, art/palette.gpl, art/blender/out",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/units.lua"] = {
      author = "AI agent (Claude, Anthropic); generated quad metadata",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/atlases.lua and the sources of assets/sprites/units.png",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/terrain.png"] = {
      author = "AI agent (Claude, Anthropic), procedural pixel art (G3 R2 terrain)",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/terrain.lua, tools/lib/artgen/terrain.lua, art/palette.gpl",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/terrain.lua"] = {
      author = "AI agent (Claude, Anthropic); generated quad metadata",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/atlases.lua and the sources of assets/sprites/terrain.png",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/fx.png"] = {
      author = "AI agent (Claude, Anthropic), procedural pixel art (G3 R2 effects)",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/fx.lua, tools/lib/artgen/fx.lua, art/src/units/*.lua, art/palette.gpl",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/fx.lua"] = {
      author = "AI agent (Claude, Anthropic); generated quad metadata",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/atlases.lua and the sources of assets/sprites/fx.png",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/ui.png"] = {
      author = "AI agent (Claude, Anthropic), original bitmap font and HUD icons (G3 R2)",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/ui.lua, tools/lib/artgen/ui.lua, tools/lib/pixfont.lua",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/ui.lua"] = {
      author = "AI agent (Claude, Anthropic); generated quad metadata",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/atlases.lua and the sources of assets/sprites/ui.png",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/items.png"] = {
      author = "AI agent (Claude, Anthropic), original procedural pixel art (G5 items atlas)",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/items.lua, tools/lib/artgen/items.lua, art/palette.gpl",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/items.lua"] = {
      author = "AI agent (Claude, Anthropic); generated quad metadata",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/atlases.lua and the sources of assets/sprites/items.png",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/light_lut.png"] = {
      author = "AI agent (Claude, Anthropic); generated palette-ramp light LUT (G3 R3)",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/src/light_ramps.lua, art/palette.gpl",
      tool = "love tools/build_sprites (tools/lib/lightlut.lua; checked by make art-check)",
      placeholder = false,
    },
    ["assets/sprites/palette.lua"] = {
      author = "AI agent (Claude, Anthropic); generated runtime palette",
      license = "Proprietary game content (NOTICE.md)",
      source = "art/palette.gpl",
      tool = "love tools/build_sprites (deterministic; checked by make art-check)",
      placeholder = false,
    },
  },
}
