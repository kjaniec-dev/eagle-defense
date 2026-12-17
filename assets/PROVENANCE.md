# Asset provenance

Every file shipped under `assets/` is listed here and in `assets/manifest.lua`. `make validate` (`tools/check_assets.lua`) enforces the manifest, and `make art-check` proves that each atlas is rebuilt from its sources with identical decoded RGBA and quad metadata.

| File | Author | Tool / method | License | Source | Placeholder |
|---|---|---|---|---|---|
| `assets/sprites/units.png` | AI agent (Claude, Anthropic), source-defined pixel art (G3 Pipeline A); the Armor "Bastion" from an original low-poly Blender model built from scratch through the Blender MCP (no downloaded models, textures, HDRIs or add-on assets) and quantised to text grids (owner decision, G3_PLAN §18.11) | `love tools/build_sprites` (deterministic, CPU only) | Proprietary (`NOTICE.md`) | `art/src/units/lancer.lua`, `sentinel.lua`, `wasp.lua`, `hammer.lua`, `bastion.lua` (+ generated `art/blender/out/bastion.lua` from `art/blender/bastion.py` and `art/blender/tank_ab.py`), `emplacement.lua`, `target.lua`, `hq.lua`; `art/src/materials.lua`; `art/palette.gpl` | No |
| `assets/sprites/units.lua` | Generated quad metadata (names, rectangles, frames, anchors) | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |
| `assets/sprites/terrain.png` | AI agent (Claude, Anthropic), deterministic procedural pixel art (G3 R2: asphalt, brick, steel, X block, water, water crests, shore, ice, forest canopy, wall shadows, rubble and scorch decals), migrated and improved from the G1 spike generators | `love tools/build_sprites` (CPU only) | Proprietary (`NOTICE.md`) | `art/src/terrain.lua`; `tools/lib/artgen/terrain.lua`, `tools/lib/artgen/noise.lua`; the water depth map in `src/render/terrain_plan.lua`; `art/palette.gpl` | No |
| `assets/sprites/terrain.lua` | Generated quad metadata | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |
| `assets/sprites/fx.png` | AI agent (Claude, Anthropic), deterministic procedural pixel art (G3 R2: projectiles, trails, muzzle flashes, impacts, cancel flash, sparks, debris, explosion flash, fireball, smoke, respawn); drop shadows and dummy hit flashes derived from the frozen R1 sprites | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/fx.lua`; `tools/lib/artgen/fx.lua`; `art/src/units/*.lua`; `art/palette.gpl` | No |
| `assets/sprites/fx.lua` | Generated quad metadata | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |
| `assets/sprites/ui.png` | AI agent (Claude, Anthropic): the original bitmap font faces (from the G1 spike) and HUD icons and badges (G3 R2); no external font | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/ui.lua`; `tools/lib/artgen/ui.lua`; `tools/lib/pixfont.lua`; `art/palette.gpl` | No |
| `assets/sprites/ui.lua` | Generated quad metadata | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |
| `assets/sprites/items.png` | AI agent (Claude, Anthropic), original deterministic procedural pixel art (G5 WP6a): six power-up icons (star, grenade, helmet, clock, shovel, tank) with two pulse frames each on a beveled red octagonal plate, the cool shield overlay (3 frames) and the helmet, clock and shovel HUD effect icons. Every glyph is drawn from scratch as a text pixel map; no sprite, icon, map or art of Battle City / Tank 1990 or any other game was copied, traced or used as a reference. Not placeholder art | `love tools/build_sprites` (CPU only) | Proprietary (`NOTICE.md`) | `art/src/items.lua`; `tools/lib/artgen/items.lua`; `art/palette.gpl` | No |
| `assets/sprites/items.lua` | Generated quad metadata | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/src/atlases.lua` and the sources above | No |
| `assets/sprites/light_lut.png` | Generated palette-ramp light LUT, 48 × 8 (G3 R3, C2): row 3 is the master palette, other rows move each colour along its lighting chain; every texel is a master-palette colour | `love tools/build_sprites` (`tools/lib/lightlut.lua`) | Proprietary (`NOTICE.md`) | `art/src/light_ramps.lua`; `art/palette.gpl` | No |
| `assets/sprites/palette.lua` | Generated runtime copy of the master palette (names and RGB) | `love tools/build_sprites` | Proprietary (`NOTICE.md`) | `art/palette.gpl` | No |

## Environment atlases

| Files | Source and method | License | Approval |
|---|---|---|---|
| `assets/sprites/terrain_countryside.png`, `assets/sprites/terrain_countryside.lua` | `art/src/terrain_countryside.lua`, `tools/lib/artgen/envterrain.lua`, `art/palette.gpl`, built with `love tools/build_sprites` | Proprietary (`NOTICE.md`) | Production candidate, consolidated art approval pending after B3 |
| `assets/sprites/terrain_industrial.png`, `assets/sprites/terrain_industrial.lua` | `art/src/terrain_industrial.lua`, `tools/lib/artgen/envterrain.lua`, `art/palette.gpl`, built with `love tools/build_sprites` | Proprietary (`NOTICE.md`) | Production candidate, consolidated art approval pending after B3 |
| `assets/sprites/terrain_winter.png`, `assets/sprites/terrain_winter.lua` | `art/src/terrain_winter.lua`, `tools/lib/artgen/envterrain.lua`, `art/palette.gpl`, built with `love tools/build_sprites` | Proprietary (`NOTICE.md`) | Production candidate, consolidated art approval pending |
| `assets/sprites/terrain_stronghold.png`, `assets/sprites/terrain_stronghold.lua` | `art/src/terrain_stronghold.lua`, `tools/lib/artgen/envterrain.lua`, `art/palette.gpl`, built with `love tools/build_sprites` | Proprietary (`NOTICE.md`) | Production candidate, consolidated art approval pending |

Codex GPT-6.2 High authored the procedural artwork, track and drain coordinates and the Industrial lamp pixel grid for B2. For B3, Codex authored the Winter snow, ice, and conifer compositions and the Stronghold flagstones, rubble plots, rampart plates, and brazier pixel grids in this repository. Small overlays reuse the project's original Classic generator with environment-specific roles. No outside samples, textures, game assets or image-generation services were used.

## SFX

| Files | Source and method | License | Approval |
|---|---|---|---|
| `assets/audio/sfx/*_PLACEHOLDER.wav` | 39 original cue recipes in `art/audio/sfx/`, rendered into 64 mono PCM variants by `tools/sfx` generator 1 and the in-repository fixed-point DSP in `tools/audio_lib` | Proprietary game content (`NOTICE.md`) | Production candidates marked PLACEHOLDER pending the consolidated G7-E listening review |

Codex authored the oscillator, envelope, filtering, noise seeds, melodic figures, and mix parameters in this repository. No third-party samples, commercial-game audio, or cloud-generated audio entered the process. Each manifest entry records its precise parameter path, size, SHA-256, generator, and placeholder status. The offline checks regenerate every WAV byte. [Per-file hashes and measurements](../docs/evidence/G7/audio/loudness.md)

## Music

The 13 OGG Vorbis files in `assets/audio/music/` come from original tracker scores in `art/audio/music/`, the Eagle call in G7_AUDIO, and the in-repository fixed-point renderer. Codex composed the notes, harmonies and arrangements without external recordings, sample packs or reference transcriptions. Each asset is proprietary game content (`NOTICE.md`) and remains a PLACEHOLDER pending the owner listening review. The manifest records the score, encoder, PCM SHA-256, OGG SHA-256 and file size. [Encoder source and licence](../docs/evidence/G7/music/encoder.md)

## AI-assisted content register

For the Steam AI-content disclosure (G9). Every file whose manifest entry has `ai_assisted = true` is listed. For the earlier Claude-authored entries, the exact model version was not recorded.

| Files | What | Made by | Human review |
|---|---|---|---|
| `assets/sprites/units.png`, `assets/sprites/units.lua` | Unit sprites and their quad metadata | AI agent (Claude) writing source data and generator code in this repository | Owner art approval, G3 (2026-12-06) |
| `assets/sprites/terrain.png`, `assets/sprites/terrain.lua` | Classic terrain atlas and its quad metadata | AI agent (Claude) writing source data and generator code in this repository | Owner art approval, G3 (2026-12-06) |
| `assets/sprites/fx.png`, `assets/sprites/fx.lua` | Effects atlas and its quad metadata | AI agent (Claude) writing source data and generator code in this repository | Owner art approval, G3 (2026-12-06) |
| `assets/sprites/ui.png`, `assets/sprites/ui.lua` | Bitmap font, HUD icons and their quad metadata | AI agent (Claude) writing source data and generator code in this repository | Owner art approval, G3 (2026-12-06) |
| `assets/sprites/light_lut.png`, `assets/sprites/palette.lua` | Light LUT and the runtime palette | AI agent (Claude) writing source data and generator code in this repository | Owner art approval, G3 (2026-12-06) |
| `assets/sprites/items.png`, `assets/sprites/items.lua` | Power-up, shield and effect icons | AI agent (Claude) writing source data and generator code in this repository | Independent reviewer's sandbox PNG-sheet approval, accepted by the owner with G5 (2026-12-11); not native art validation |
| `assets/sprites/terrain_countryside.png`, `assets/sprites/terrain_countryside.lua` | Countryside atlas and quad metadata | OpenAI Codex writing original source data and deterministic generator code | Final independent review PASS at `601edcc`. Consolidated owner art approval pending |
| `assets/sprites/terrain_industrial.png`, `assets/sprites/terrain_industrial.lua` | Industrial atlas, lamp pixel grid and quad metadata | OpenAI Codex writing original source data and deterministic generator code | Final independent review PASS at `601edcc`. Consolidated owner art approval pending |
| `assets/sprites/terrain_winter.png`, `assets/sprites/terrain_winter.lua` | Winter atlas and quad metadata | OpenAI Codex GPT-6.2 High writing original source data and deterministic generator code | Pending independent and consolidated owner art review |
| `assets/sprites/terrain_stronghold.png`, `assets/sprites/terrain_stronghold.lua` | Stronghold atlas, animated brazier frames, and quad metadata | OpenAI Codex GPT-6.2 High writing original source data and deterministic generator code | Pending independent and consolidated owner art review |


### G7-D SFX file register

OpenAI Codex wrote the original Lua recipes and offline synthesis pipeline for all entries below. Independent technical review passed for G7-D. Consolidated owner listening remains pending.

| Cue | AI-assisted WAV files |
|---|---|
| `brick_break` | `assets/audio/sfx/brick_break_1_PLACEHOLDER.wav`, `assets/audio/sfx/brick_break_2_PLACEHOLDER.wav`, `assets/audio/sfx/brick_break_3_PLACEHOLDER.wav` |
| `bullet_cancel` | `assets/audio/sfx/bullet_cancel_1_PLACEHOLDER.wav`, `assets/audio/sfx/bullet_cancel_2_PLACEHOLDER.wav` |
| `carrier_spawn` | `assets/audio/sfx/carrier_spawn_PLACEHOLDER.wav` |
| `clock_end` | `assets/audio/sfx/clock_end_PLACEHOLDER.wav` |
| `explode_heavy` | `assets/audio/sfx/explode_heavy_1_PLACEHOLDER.wav`, `assets/audio/sfx/explode_heavy_2_PLACEHOLDER.wav` |
| `explode_small` | `assets/audio/sfx/explode_small_1_PLACEHOLDER.wav`, `assets/audio/sfx/explode_small_2_PLACEHOLDER.wav`, `assets/audio/sfx/explode_small_3_PLACEHOLDER.wav` |
| `extra_life` | `assets/audio/sfx/extra_life_PLACEHOLDER.wav` |
| `grenade_blast` | `assets/audio/sfx/grenade_blast_PLACEHOLDER.wav` |
| `hit_armor` | `assets/audio/sfx/hit_armor_1_PLACEHOLDER.wav`, `assets/audio/sfx/hit_armor_2_PLACEHOLDER.wav` |
| `hit_bound` | `assets/audio/sfx/hit_bound_1_PLACEHOLDER.wav`, `assets/audio/sfx/hit_bound_2_PLACEHOLDER.wav`, `assets/audio/sfx/hit_bound_3_PLACEHOLDER.wav` |
| `hit_brick` | `assets/audio/sfx/hit_brick_1_PLACEHOLDER.wav`, `assets/audio/sfx/hit_brick_2_PLACEHOLDER.wav`, `assets/audio/sfx/hit_brick_3_PLACEHOLDER.wav` |
| `hit_steel` | `assets/audio/sfx/hit_steel_1_PLACEHOLDER.wav`, `assets/audio/sfx/hit_steel_2_PLACEHOLDER.wav`, `assets/audio/sfx/hit_steel_3_PLACEHOLDER.wav` |
| `hq_destroyed` | `assets/audio/sfx/hq_destroyed_PLACEHOLDER.wav` |
| `hq_hit` | `assets/audio/sfx/hq_hit_PLACEHOLDER.wav` |
| `ice_skid` | `assets/audio/sfx/ice_skid_1_PLACEHOLDER.wav`, `assets/audio/sfx/ice_skid_2_PLACEHOLDER.wav` |
| `pickup_clock` | `assets/audio/sfx/pickup_clock_PLACEHOLDER.wav` |
| `pickup_generic` | `assets/audio/sfx/pickup_generic_PLACEHOLDER.wav` |
| `pickup_helmet` | `assets/audio/sfx/pickup_helmet_PLACEHOLDER.wav` |
| `pickup_shovel` | `assets/audio/sfx/pickup_shovel_PLACEHOLDER.wav` |
| `pickup_star` | `assets/audio/sfx/pickup_star_PLACEHOLDER.wav` |
| `player_destroyed` | `assets/audio/sfx/player_destroyed_PLACEHOLDER.wav` |
| `player_eliminated` | `assets/audio/sfx/player_eliminated_PLACEHOLDER.wav` |
| `player_respawn` | `assets/audio/sfx/player_respawn_PLACEHOLDER.wav` |
| `player_stunned` | `assets/audio/sfx/player_stunned_1_PLACEHOLDER.wav`, `assets/audio/sfx/player_stunned_2_PLACEHOLDER.wav` |
| `player_upgraded` | `assets/audio/sfx/player_upgraded_PLACEHOLDER.wav` |
| `powerup_removed` | `assets/audio/sfx/powerup_removed_PLACEHOLDER.wav` |
| `powerup_spawned` | `assets/audio/sfx/powerup_spawned_PLACEHOLDER.wav` |
| `shield_deflect` | `assets/audio/sfx/shield_deflect_1_PLACEHOLDER.wav`, `assets/audio/sfx/shield_deflect_2_PLACEHOLDER.wav` |
| `shield_end` | `assets/audio/sfx/shield_end_PLACEHOLDER.wav` |
| `shot_enemy` | `assets/audio/sfx/shot_enemy_1_PLACEHOLDER.wav`, `assets/audio/sfx/shot_enemy_2_PLACEHOLDER.wav`, `assets/audio/sfx/shot_enemy_3_PLACEHOLDER.wav` |
| `shot_enemy_power` | `assets/audio/sfx/shot_enemy_power_1_PLACEHOLDER.wav`, `assets/audio/sfx/shot_enemy_power_2_PLACEHOLDER.wav` |
| `shot_player` | `assets/audio/sfx/shot_player_1_PLACEHOLDER.wav`, `assets/audio/sfx/shot_player_2_PLACEHOLDER.wav`, `assets/audio/sfx/shot_player_3_PLACEHOLDER.wav` |
| `shot_player_fast` | `assets/audio/sfx/shot_player_fast_1_PLACEHOLDER.wav`, `assets/audio/sfx/shot_player_fast_2_PLACEHOLDER.wav`, `assets/audio/sfx/shot_player_fast_3_PLACEHOLDER.wav` |
| `shovel_end` | `assets/audio/sfx/shovel_end_PLACEHOLDER.wav` |
| `shovel_warning` | `assets/audio/sfx/shovel_warning_PLACEHOLDER.wav` |
| `spawn_marker` | `assets/audio/sfx/spawn_marker_1_PLACEHOLDER.wav`, `assets/audio/sfx/spawn_marker_2_PLACEHOLDER.wav` |
| `steel_break` | `assets/audio/sfx/steel_break_1_PLACEHOLDER.wav`, `assets/audio/sfx/steel_break_2_PLACEHOLDER.wav` |
| `stun_end` | `assets/audio/sfx/stun_end_PLACEHOLDER.wav` |
| `tread_loop` | `assets/audio/sfx/tread_loop_PLACEHOLDER.wav` |

For artwork, `reproducibility = "bit-exact"` means `make art-check` rebuilds the decoded RGBA pixels and quad metadata identically from the sources; the file bytes themselves are pinned by the manifest `sha256`.

### G7-E music file register

Composing agent for all rows is OpenAI Codex. The linked scores carry each motif and harmonic derivation. Independent technical review and owner artistic approval are pending.

| Candidate OGG | Tracker source | Motif derivation |
|---|---|---|
| `assets/audio/music/theme_classic_PLACEHOLDER.ogg` | [Score](../art/audio/music/theme_classic.lua) | Reference Dorian call and countermelody |
| `assets/audio/music/theme_countryside_PLACEHOLDER.ogg` | [Score](../art/audio/music/theme_countryside.lua) | Major-third Mixolydian call in 6/8 |
| `assets/audio/music/theme_industrial_PLACEHOLDER.ogg` | [Score](../art/audio/music/theme_industrial.lua) | Phrygian call fragments with a lowered-second answer |
| `assets/audio/music/theme_winter_PLACEHOLDER.ogg` | [Score](../art/audio/music/theme_winter.lua) | Augmented Aeolian bell call |
| `assets/audio/music/theme_stronghold_PLACEHOLDER.ogg` | [Score](../art/audio/music/theme_stronghold.lua) | Raised-seventh call with brass and countermelody |
| `assets/audio/music/stinger_start_classic_PLACEHOLDER.ogg` | [Score](../art/audio/music/stinger_start_classic.lua) | Dorian call head on pulse |
| `assets/audio/music/stinger_start_countryside_PLACEHOLDER.ogg` | [Score](../art/audio/music/stinger_start_countryside.lua) | Mixolydian call head with echo and pluck |
| `assets/audio/music/stinger_start_industrial_PLACEHOLDER.ogg` | [Score](../art/audio/music/stinger_start_industrial.lua) | Phrygian call head over saw and metal hits |
| `assets/audio/music/stinger_start_winter_PLACEHOLDER.ogg` | [Score](../art/audio/music/stinger_start_winter.lua) | Aeolian call head on bells and detuned pad |
| `assets/audio/music/stinger_start_stronghold_PLACEHOLDER.ogg` | [Score](../art/audio/music/stinger_start_stronghold.lua) | Harmonic-minor call head with FM brass and timpani |
| `assets/audio/music/jingle_clear_PLACEHOLDER.ogg` | [Score](../art/audio/music/jingle_clear.lua) | D major ascending call and cadence |
| `assets/audio/music/jingle_over_PLACEHOLDER.ogg` | [Score](../art/audio/music/jingle_over.lua) | D minor falling inversion |
| `assets/audio/music/fanfare_complete_PLACEHOLDER.ogg` | [Score](../art/audio/music/fanfare_complete.lua) | D major brass call with square-wave answer |

## Sources (not shipped)

- `art/` holds the sources. It is outside `assets/` and is never packed into the `.love` (`tools/build_love.sh` packs only `main.lua conf.lua src config levels assets`).
- Every sprite is a hand-placed, text-indexed pixel map written in this repository. Shading is resolved by the compiler (`tools/lib/spritec.lua`) against one fixed top-left light. No reference sprites, eagle art, tile patterns, HUD layouts, logos or palettes from Battle City / Tank 1990 or any other game were traced, copied or used as a palette source (ART_DIRECTION §5).
- The palette `art/palette.gpl` is the G1 concept-A master palette (`docs/art/mockups/palette.gpl`), unchanged.
- Blender files live under `art/blender/` (`*.py` model scripts, `*.blend` scenes, `ab-r1/` the R1 A/B data, `out/bastion.lua` the generated Bastion grids). They are sources, never shipped or packed into the `.love`; only the built atlas ships.
- AI-generated content must be disclosed in the Steam AI-content survey (G9).

Rules: see `docs/ART_DIRECTION.md` §5 and §7. Never add files copied from Battle City / Tank 1990 or from any other game.
