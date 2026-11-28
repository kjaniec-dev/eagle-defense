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
  },
}
