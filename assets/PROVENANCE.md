# Asset provenance

Every file shipped under `assets/` is listed here and in `assets/manifest.lua`. `make validate` (`tools/check_assets.lua`) enforces the manifest, and `make art-check` proves that each atlas is rebuilt from its sources with identical decoded RGBA and quad metadata.

| File | Author | Tool / method | License | Source | Placeholder |
|---|---|---|---|---|---|
| `assets/sprites/units.png` | AI agent (Claude, Anthropic), source-defined pixel art (G3 Pipeline A) | `love tools/build_sprites` (deterministic, CPU only) | Proprietary (`NOTICE.md`) | `art/src/units/lancer.lua`, `sentinel.lua`, `wasp.lua`, `hammer.lua`, `bastion.lua`, `emplacement.lua`, `target.lua`, `hq.lua`; `art/src/materials.lua`; `art/palette.gpl` | No |
| `assets/sprites/units.lua` | Generated quad metadata (names, rectangles, frames, anchors) | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |

## Sources (not shipped)

- `art/` holds the sources. It is outside `assets/` and is never packed into the `.love` (`tools/build_love.sh` packs only `main.lua conf.lua src config levels assets`).
- Every sprite is a hand-placed, text-indexed pixel map written in this repository. Shading is resolved by the compiler (`tools/lib/spritec.lua`) against one fixed top-left light. No reference sprites, eagle art, tile patterns, HUD layouts, logos or palettes from Battle City / Tank 1990 or any other game were traced, copied or used as a palette source (ART_DIRECTION §5).
- The palette `art/palette.gpl` is the G1 concept-A master palette (`docs/art/mockups/palette.gpl`), unchanged.
- Blender experiment files (if any) live under `art/blender/`; renders there are reference material only, never shipped.
- AI-generated content must be disclosed in the Steam AI-content survey (G9).

Rules: see `docs/ART_DIRECTION.md` §5 and §7. Never add files copied from Battle City / Tank 1990 or from any other game.
