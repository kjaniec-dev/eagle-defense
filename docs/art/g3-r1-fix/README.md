# G3 art round R1 — fix pass (review material)

**Status:** ready for final owner art approval of R1. R2 does not start before that approval. The original R1 material is kept unchanged in [`../g3-r1/`](../g3-r1/README.md) for comparison.

**Inputs:** the independent R1 review (PR #5 at `594b58a`, art corrections R1-01..R1-07, technical corrections T1..T3) and the owner's binding decisions, recorded in G3_PLAN §18.11 before the work:

| Decision | Ruling |
|---|---|
| Lancer blind A/B | X. The key was opened after the choice: **X = hand-authored**, which keeps shipping. |
| Bastion blind A/B | X. The key was opened after the choice: **X = Blender**. Bastion now ships from the Blender pipeline. This follows the owner's explicit preference. The §8.2 objective criteria were a tie, not a win. |
| HQ plinth | **Octagonal**. ART_DIRECTION §5 and G3_PLAN §5 are amended. |
| R1-01..R1-07, T1..T3 | Approved. No validation threshold was relaxed. |

All images are **sandbox evidence**: built on Linux and rendered on the CPU, or captured under Xvfb with llvmpipe. Nobody has looked at them on a real display. The art gate is the owner's review at 1× and 3× on a real display (ART_DIRECTION §7.3).

## What changed

| Item | Change | Identity kept |
|---|---|---|
| R1-01 Lancer | The hull is 12 px wide instead of 10. The 3 px tracks keep the 18 px footprint, so no silhouette was pushed toward another design. It has an arrowhead nose with a headlight, and a two-baffle muzzle brake that stands clear of the nose (a dark notch between the baffles). The gun is longer and clearer, and there is a stowage bin. | Gold / teal ramps, the domed cast turret with its cupola, the louvred engine deck, top-left shading |
| R1-02 Sentinel | A square bevelled turret on a flat deck, so it reads as a raised block. It has a mantlet, a round commander hatch, a periscope, a separate bow plate (panel line) with headlights, and twin fuel drums. It is shorter than the Lancer and much smaller than the Hammer. | Compact basic tank, short gun, steel |
| R1-03 Wasp | The single flat hull plate becomes a bonnet (a lit panel) with a headlight and the driver's vision slit. Behind it are a darker crew cab with the ball turret, wheel-arch fender plates over each axle, and a louvred rear engine deck. | Four exposed wheels on axles (the wheeled cross silhouette, mask unchanged), thin gun |
| R1-04 Hammer | Full-width heavy hull with wide tracks and a short glacis. A big chamfered turret is set far back, with a mantlet, a commander cupola, a loader hatch and a bustle; the details are deliberately asymmetric so the turret does not read as a "face". Spare track links sit on the fender. The very long gun has a bore evacuator and a blunt 6 px "hammer-head" muzzle. | Long-gun heavy tank, rear turret |
| R1-05 Bastion | Now Blender-pipeline (owner choice). The flat side strips become **segmented skirts**: three thick bevelled plates per side on a dark rail, with gaps that show the running gear. Damage per hit stage is modelled on the 3D model itself: **s3** loses the front-left plate and gets a dent; **s2** also loses the rear-right plate, the front-right plate hangs and there is glacis scorch; **s1** adds a hanging rear-left plate, the left applique is blown off and the turret roof is cracked. In addition, the armour ramp gets one luminance step darker per stage: bright violet → charred near-black. The silhouette is identical in every stage. Quantisation now uses k-means tone cuts, which removes the flat-roof "noise" of the A/B candidate. The hull gets a lower albedo, so the turret separates from the deck. | The A/B model's hull, square turret with applique, short thick gun and heavy mantlet |
| R1-06 Destroyed HQ | One non-mirrored layer: the top-right corner of the plinth is blown off, a scorched crater with embers sits off centre, and cracks run out unevenly. Recognisable but dulled emblem fragments remain: the raised left wing still standing, the head with its amber beak lying to the right, the cracked crimson breast shield and tail chips. The beacon is dead. The intact HQ is unchanged. | Octagonal plinth, the same eagle vocabulary |
| R1-07 Emplacement | The barrel now runs over the mount to its trunnion, with a recoil sleeve and a muzzle ring. A bevelled traverse ring surrounds the domed mount. The pad has two steps (outer rim and inner deck plate) with four anchor bolts. A new lighter **neutral** grey ramp for the pad and mount makes the dark metal barrel and ring read; it has no faction hue. | Neutral greys, octagonal bolted pad, sight lens |
| Target | Unchanged (as the review asked). | |

## Files

| File | What |
|---|---|
| `units-before-after-1x.png`, `-3x.png` | **Before** (the shipped atlas at `594b58a`) next to **after**, for every variant: all 4 directions at frame 0 plus the up track frames, on asphalt and ice. For Bastion, "before" is the R1 hand-authored set that shipped then; the Blender candidate the owner chose is in `../g3-r1/ab-blind-*.png` |
| `units-before-after-closeup-8x.png` | The same comparison enlarged, facing up and right |
| `units-sheet-1x.png`, `-3x.png`, `-6x.png` | Every variant, all directions and frames, on asphalt and ice. View the 1× file at 100 % for true size |
| `units-lineup-1x.png`, `-4x.png` | Frame 0 in 4 directions on the asphalt, brick, water, forest and ice colours (flat stand-ins until the R2 terrain) |
| `units-closeup-8x.png`, `units-props-8x.png` | Tanks, and the dummies and HQ, enlarged |
| `preview/*.apng.png`, `preview/*-strip.png` | Animated previews (APNG, 4×) and their frame strips |
| `ingame-<arena>-canvas-640x360-sandbox.png` | The **actual internal canvas** (640 × 360) of the real app at tick 120 |
| `ingame-<arena>-window-1920x1080-sandbox.png` | The **actual window** capture (1920 × 1080, 3× integer scale) of the same frame |
| `ingame-captures.txt` | Provenance for those four files: dims, sha256, scale, offset, the SMOKE line, the renderer and the commit. Written by `make review-captures`, which fails closed unless every check passes: PNG IHDR = name = decoded size, SMOKE OK with the expected arena, sizes and hash, and every window pixel equal to its canvas pixel at the reported scale (2,073,600 checked, 0 mismatches per arena) |

Regenerate (the sheets and previews were checked byte-identical in the sandbox):

```sh
love tools/build_sprites --sheet docs/art/g3-r1-fix
love tools/build_sprites --preview docs/art/g3-r1-fix/preview
mkdir -p build/before && git archive 594b58a art | tar -x -C build/before
love tools/build_sprites --compare build/before docs/art/g3-r1-fix
make review-captures   # on a clean tree; copy build/review-captures/ingame-* here
```

## Technical art validation (`make art-check`, part of `make check`)

| Rule (G3_PLAN §11.1, C1) | Result |
|---|---|
| Atlas rebuilt from sources: decoded RGBA and quad metadata identical | PASS (RGBA sha256 `31473cca…`) |
| Palette ≤ 48 colours, every pixel a palette colour, alpha 0/255 | PASS (48; `art/palette.gpl` unchanged) |
| Outline rule on every gameplay sprite, every direction and frame | PASS |
| Directional consistency ≤ 4 px vs the rotated up mask | PASS |
| Shading follows the top-left light, every design, variant, direction and frame | PASS. One Bastion damage layout first failed this rule (s1 facing right, r = −0.001); the damage was redistributed. The rule was not relaxed |
| Track frames keep the silhouette and differ in pixels | PASS |
| Silhouette IoU ≤ 0.80 for every pair of the five designs | PASS. Worst pair 0.784 (Bastion/Wasp); before the fix it was 0.790. No threshold exception was needed or requested |

Pairwise IoU (the same in all four directions):

| | Sentinel | Wasp | Hammer | Bastion |
|---|---|---|---|---|
| Lancer | 0.737 | 0.693 | 0.732 | 0.736 |
| Sentinel | | 0.686 | 0.543 | 0.629 |
| Wasp | | | 0.614 | 0.784 |
| Hammer | | | | 0.744 |

During the pass, a 20 px-wide Lancer pushed Lancer/Hammer to 0.853 and Lancer/Bastion to 0.824. I did not ask for an exception: the Lancer kept its 18 px footprint and gained hull width from narrower tracks, and the Hammer was redesigned under R1-04. Both results are pictured above.

New tests prove the following:
- Bastion is built from the Blender data.
- Every hit stage changes the rendered geometry, not only the palette.
- Armour luminance falls stage by stage.
- The silhouette is the same in every stage.
- A missing stage fails the build.
- The destroyed HQ is asymmetric (≥ 100 px) and differs from the intact HQ (≥ 200 px), and the wing, beak and shield colours survive.
- The R1 A/B data is preserved.
- The before/after sheet is laid out correctly and refuses mismatched palettes.

## Blender

- **Bastion:** `art/blender/bastion.py` (it reuses the helpers in `tank_ab.py`). It ran through the Blender MCP on Blender 5.3 in the separate `EagleAB` scene; the owner's default scene was not modified. The run covered 4 stages × 4 directions × 3 frames × 2 passes (ID and shading) at 8×, then a deterministic k-means quantisation to `art/blender/out/bastion.lua`. The scene is kept as `art/blender/bastion_ship.blend`. There are no downloaded models, textures, HDRIs or add-on assets, and no hand corrections.
- **Lancer:** hand-authored (owner choice). The Blender Lancer stays a recorded experiment.
- **R1 A/B record:** `art/blender/ab-r1/{lancer,bastion}.lua` are unchanged, and the blind sheets and key are in `../g3-r1/`.
- Blender is a source tool only. The build, the runtime and the `.love` never need it.

## Honest self-assessment

- **Stronger than R1:**
  - The Lancer reads as a broad medium tank with a clear gun and brake.
  - The Sentinel reads as a compact tank with a square turret instead of a mottled block.
  - The Wasp reads as an armoured car with bonnet, cab and engine deck.
  - The Hammer reads as a heavy gun tank at a glance.
  - Bastion's stages read structurally at 1×, and its turret no longer flickers.
  - The ruined HQ is clearly different from the intact one.
  - The emplacement's barrel and mount read.
- **Still open for the owner's eye:**
  - The Hammer's muzzle block and bore evacuator make a cross-like gun outline. I think this is a strong identity cue, but it is a matter of taste.
  - The Bastion skirts (Blender) are brighter and more saturated than the hand-drawn armour was, so s4 is a vivid violet.
  - The Sentinel's twin drums are a symmetric pair; facing down they can hint at a "face" at 8×. At 1× and 3× this is not noticeable.
  - The emplacement's rim highlights include a few white pixels.
- **In the game:** only the Lancer and the emplacement appear in the current arenas (the captures). Enemy designs appear in play only from R3, as skins on dummies in the showcase arena.
