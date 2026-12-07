# G3 art round R1 — hero assets (review material)

> **Superseded by the R1 fix pass:** see [`../g3-r1-fix/README.md`](../g3-r1-fix/README.md). This folder is kept unchanged as the R1 record (only the two mislabelled capture names were corrected). The owner chose X/X in the blind A/B below: Lancer X = hand-authored, **Bastion X = Blender** (G3_PLAN §18.11).

**Status:** ready for owner art review (G3_PLAN §11.3, §18.10). These are review sheets, not shipped files. The shipped atlas is `assets/sprites/units.png` + `units.lua`, built from `art/src/` by `love tools/build_sprites`. R2 does not start before the owner explicitly approves R1.

All images are **sandbox evidence**: CPU-rendered PNGs, built on Linux. They have not been checked on a real display. The owner's review at 1× and 3×/4× on a real display is the art gate (ART_DIRECTION §7.3).

## What is in R1

| Asset | Design | Variants × directions × frames |
|---|---|---|
| Player "Lancer" | Slim, long medium tank: arrowhead glacis with headlights, round cast turret with a commander cupola, long gun with a muzzle brake, louvred engine deck | P1 gold, P2 teal × 4 × 3 |
| Basic "Sentinel" | Compact line tank: narrow tracks, square soft-domed turret, short gun, twin fuel drums | 1 × 4 × 3 |
| Fast "Wasp" | 4 × 4 scout car: wedge nose, four exposed wheels on axles, ball turret, thin gun | 1 × 4 × 3 (rolling tyre treads) |
| Power "Hammer" | Heavy gun tank: very long gun with a bore evacuator, big turret set far back, vision blocks | 1 × 4 × 3 |
| Armor "Bastion" | Wide assault tank: full-length riveted armour skirts, broad turret with applique, short thick gun, heavy mantlet | 4 hit stages (s4 fresh → s1 last hit) × 4 × 3 |
| Turret dummy | Neutral bolted gun emplacement with a domed mount | 1 × 4 × 1 |
| Target dummy | Practice target plate on a skid (ivory/slate, deliberately no red: red-white is the power-up signal) | 1 image |
| HQ emblem | Original heraldic eagle "displayed" (wings raised, head in profile facing left, amber beak, crimson breast shield, fanned tail) on a bevelled octagonal slate plinth with a warm beacon | intact, destroyed |

Every tank is 24 × 24 px including its 1 px outline. All shading is resolved against one top-left light **after** rotation, so every direction is lit from the top-left (G3_PLAN §5).

## Files

| File | What |
|---|---|
| `units-sheet-1x.png`, `-3x.png`, `-6x.png` | Every variant, all 4 directions × all frames, on dark asphalt and bright ice. View the 1× file at 100 % for true size |
| `units-lineup-1x.png`, `-4x.png` | Frame 0 of every variant in 4 directions on asphalt, brick, water, forest and ice colours (flat stand-ins until the R2 terrain) |
| `units-closeup-8x.png` | Tanks facing up and right, enlarged |
| `units-props-8x.png` | Emplacement, target, HQ intact and destroyed, enlarged |
| `preview/*.apng.png` | Animated previews (APNG, 4×): each tank drives in all 4 directions over scrolling ground. Open in a browser or Quick Look; other viewers show frame 1 |
| `preview/*-strip.png` | The same 12 preview frames side by side |
| `ab-blind-1x.png`, `-3x.png`, `-6x.png` | **Blind** Blender A/B (below) |
| `AB-KEY-open-after-choosing.txt` | The A/B key and metrics. **Open it only after choosing X or Y per row** |
| `blender-render-*-8x.png` | Two of the raw 8× Blender shading renders (reference only) |
| `ingame-*-canvas-640x360-sandbox.png` | The real app (`make smoke`, tick 120) with the R1 sprites in play over the G2 **placeholder** terrain and HUD. These are **640×360 internal canvas captures**, not window captures: they were first committed as `ingame-*-1920x1080-sandbox.png`, which was wrong (the run used a 1920×1080 window at 3× integer scale, but the files are the canvas). Content unchanged. Sandbox capture (Xvfb, llvmpipe); the smoke verified the window pixel-perfect. Verified canvas + window pairs come from `make review-captures` (`tools/review_captures.sh`) |

Regenerate (byte-identical; checked in the sandbox). **Only at commit `594b58a`**: at a later HEAD these commands draw the revised art and would overwrite this R1 record (the fix pass writes to `docs/art/g3-r1-fix/`):

```sh
git checkout 594b58a
love tools/build_sprites --sheet docs/art/g3-r1
love tools/build_sprites --preview docs/art/g3-r1/preview
love tools/build_sprites --ab docs/art/g3-r1      # needs art/blender/out/*.lua (art/blender/ab-r1/ after R1)
```

## Technical art validation (`make art-check`, part of `make check`)

| Rule (G3_PLAN §11.1, C1) | Result |
|---|---|
| Atlas rebuilt from sources: decoded RGBA and quad metadata identical | PASS (RGBA sha256 `f59bcb3a…`) |
| Palette ≤ 48 colours, every pixel a palette colour, alpha 0/255 | PASS (48) |
| Outline rule on every gameplay sprite (tanks, dummies, HQ), every direction and frame | PASS |
| Directional consistency ≤ 4 px vs the rotated up mask | PASS (0 px for every design) |
| Shading follows the top-left light (positive luminance correlation with −(x + y)) | PASS, every design/variant/direction/frame |
| Track frames keep the silhouette and differ in pixels | PASS |
| Silhouette IoU ≤ 0.80 for every pair of the five designs | PASS (worst pair 0.790, Hammer/Lancer; Lancer/Sentinel 0.789) |

These objective checks **support, but do not replace**, the owner's art approval (C1).

Pairwise IoU (same in all four directions):

| | Sentinel | Wasp | Hammer | Bastion |
|---|---|---|---|---|
| Lancer | 0.789 | 0.705 | 0.790 | 0.773 |
| Sentinel | | 0.692 | 0.749 | 0.675 |
| Wasp | | | 0.668 | 0.788 |
| Hammer | | | | 0.711 |

(Exact values: `love tools/build_sprites --check`.) Meeting IoU ≤ 0.80 shaped the footprints: Lancer is slim and long, Sentinel compact, Hammer rear-heavy with a long gun, Bastion fills the box, Wasp is a wheeled cross.

## Blender MCP A/B experiment (G3-D8: GO, bounded, §8.2)

- **Ran**: yes, through the Blender MCP connected to Blender 5.3 on the owner's Mac, in a separate scene `EagleAB`; the owner's default scene was not modified.
- **Method**: low-poly Lancer and Bastion built from scratch in Python (`art/blender/tank_ab.py`; no downloaded models, textures, HDRIs or add-on assets). Fixed orthographic top-down camera, one fixed sun from the top-left (the model rotates for the 4 directions, the light does not), 8× renders (192 × 192) in a flat material-ID pass (Workbench) and a shading pass (EEVEE). A deterministic script downsamples each 8 × 8 block to a material and a tone (per-material luminance quantiles), giving `art/blender/out/{lancer,bastion}.lua`. The game-side tool maps those onto the **same palette ramps** as the hand-authored variant and adds the same outline.
- **No hand corrections** were applied to the Blender candidate; the sheet shows the deterministic quantisation plus outline. (The plan allows hand correction; within the time box I chose to show the raw pipeline output so the comparison is honest.)
- **Sources kept**: `art/blender/tank_ab.py`, `art/blender/{lancer,bastion}.blend`, `art/blender/out/*.lua`. Outside `assets/`, never packed into the `.love`.

Objective adoption criteria (from the key file):

| Criterion | Lancer hand / Blender | Bastion hand / Blender |
|---|---|---|
| 1a Directional consistency (max differing px) | 0 / 0 | 0 / 0 |
| 1b Shading violations vs the top-left light | 0 / 0 (weakest correlation 0.222 / 0.056) | 0 / 0 (0.197 / 0.265) |
| 2 Distinctness (max IoU vs the other designs) | 0.790 / 0.786 | 0.788 / 0.784 |
| 3 Owner blind preference at 1× and 3× | **pending** | **pending** |

Criterion 1 asks for *fewer* shading violations; both candidates have none, so the Blender version cannot win it outright; it ties. Criterion 2 is a near tie that slightly favours Blender. Under §8.2 the Blender version is adopted only if it wins all three, so unless the owner rules otherwise, **the hand-authored sprites ship and the experiment is recorded as tried**. My own read (not blind, since I built both): the Blender Lancer is flatter and less defined, and the Blender Bastion is noisier. The hand-authored versions read better at 1×.

## Originality (ART_DIRECTION §5)

- Every sprite is a text pixel map written in this repository and lit by the compiler. No reference sprites, eagle, tile patterns, HUD, logos or palettes were traced or sampled. The palette is the G1 concept-A master palette, unchanged.
- The HQ is a heraldic "displayed" eagle (wings spread and raised, head in profile) on an octagonal plinth, drawn from scratch. It is not the reference game's standing eagle.
- The tank designs are original silhouettes (slim arrowhead Lancer, wheeled Wasp, skirted Bastion, and so on); none reproduces a reference tank sprite.

## Honest self-assessment

- **Stronger than the G1 spike:** silhouettes are clearly distinct (measurably so), turrets read as raised volumes in all four directions, the tracks animate convincingly, and the HQ now reads as an eagle emblem at 24 px.
- **Still below top-tier hand pixel art:**
  - Enemy hulls are large, fairly plain plates; a fix pass could add panel lines, tools and stowage.
  - Lancer's slim hull, needed for the IoU target, makes it look a little narrow.
  - Some details (the Bastion rivets, the cupola blocks) are generic.
  - The destroyed HQ uses mirrored, so symmetric, cracks.
  - The HQ plinth is **octagonal**, not hexagonal as G3_PLAN §5 suggested, because the spread wings do not fit a hexagon at 24 px. This needs an owner decision.
- **In the game:** tanks and dummies are drawn from the atlas at integer positions. Track frames advance with forward travel, one frame per pixel, counted on sim ticks only. They hold when the tank is blocked or skidding on ice. A hit tank blinks. The other test layers cover this: the animation specs, and a purity spec that replays all eight goldens with the presentation attached and asserts the world is unchanged and hashes are equal.
- **Not done in R1 (by design):** terrain, effects, HUD, lighting and bloom (R2/R3). In the game, the R1 sprites are drawn over the G2 placeholder terrain. Enemy designs appear in play only from R3, as skins on dummies in the showcase arena.
