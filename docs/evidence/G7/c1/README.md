# G7-C1 independent review package

The C1 implementation tested in the sandbox is `54eadfc8e72f701aaa9962a6ccdd575977262d76` (tree `4430ef4c8abda892128f8319e8a11508a8739deb`). Its base is `g7/integration` at `64883239326df5a5b140a71ee38a721e9c9a4c20` (tree `79f08881d475d8d5df13a584cdc079510c193979`), including the approved G7-B art freeze and its corrected pin assertion. The Draft PR body records the exact review HEAD including the evidence.

Stages 03–10 use Classic Brick. Stages 11–20 use Countryside. The campaign catalog runs from Opening Gate through Riverside Stand. Solo routes offer a central fallback or a way to rotate between flanks. In co-op, several stages offer distinct sectors or crossing duties. Crossing fire through shared lanes is a deliberate challenge in stages 05, 08 and 17. Recovery stages lower the tactical load through breaks in cover, readable approach lanes or room to collect drops.

## Battlefield overview

Both overviews crop the 312 × 312 battlefield from the real app's 640 × 360 canvas at tick 1. The individual renders include the HUD. All captures use rules 3, 2P, Balanced post and 1× scale under Linux aarch64, LÖVE 11.5, Xvfb and Mesa llvmpipe. [Capture hashes](captures.sha256)

![Classic Brick stages 03–10](classic.png)

![Countryside stages 11–20](countryside.png)

## Stage order and intended challenge

Difficulty, terrain modifier and intended 1P/2P times follow the approved matrix. The roster columns and explicit spawn strings use B (Basic), F (Fast), P (Power) and A (Armor). Carrier entries are 4, 11 and 18. Each stage link opens its individual sandbox render. [Approved campaign design](../../../design/G7_CAMPAIGN.md)

| Render | D (TM) | Roster B/F/P/A | Explicit sequence | 1P / 2P target | Tactical intent |
|---|---:|---|---|---|---|
| [03 Mortar Rows](fields/stage03.png) | 2.5 (+0.5) | 12/5/3/0 | `BBFBBFBBPBBFBFPBBBFP` | 110 / 70 s | Recovery. Shoot a new gate through the offset terraces or use an existing opening. |
| [04 Twin Chimneys](fields/stage04.png) | 3.0 (+0.5) | 10/6/3/1 | `BBBFBBFPBFBPFFBFBBAP` | 120 / 80 s | Steel-backed fallback. Fast pressure comes down the central avenue; flues let players rotate. |
| [05 Crossfire Court](fields/stage05.png) | 3.5 (+0.0) | 9/5/4/2 | `BFBBFPABBFPBFPBBFBPA` | 125 / 80 s | Hold the court edges. Split entrances in co-op, using the corners to break crossfire. |
| [06 Kiln Alleys](fields/stage06.png) | 3.0 (+0.0) | 10/5/4/1 | `BFPBFBBBPBFBBFPBPBAF` | 110 / 75 s | Recovery. Three long approach lanes converge in a wide HQ forecourt. |
| [07 Red Maze](fields/stage07.png) | 4.0 (+0.5) | 8/6/4/2 | `FBFBFBFBPFBPBFBPBAPA` | 135 / 85 s | Breach maze walls to intercept fast tanks and reach drops. |
| [08 Steel Seam](fields/stage08.png) | 4.5 (+0.5) | 7/6/4/3 | `BFBPAFBFPBFABFPBFBAP` | 145 / 95 s | Defend three breakable plugs. Shoot through water windows or breach a lane to take the north field. |
| [09 Paper Walls](fields/stage09.png) | 3.5 (+0.0) | 10/3/5/2 | `BPBBPBFBPBBPFBABPFBA` | 125 / 80 s | Recovery. Break some screens to open lines and leave others as cover against spaced Power tanks. |
| [10 Garrison Square](fields/stage10.png) | 5.5 (+1.0) | 7/5/5/3 | `BBFBFBPFBPAFBPBAFPAP` | 155 / 100 s | Finale. Use the pillar field and ring gates to hold alternating approaches as heavy tanks arrive. |
| [11 Hedgerow Run](fields/stage11.png) | 3.5 (+0.5) | 10/5/3/2 | `BBFBBFBPBFBABFPBFBPA` | 135 / 85 s | Chapter opener. Learn what hedges hide by moving between staggered gaps. |
| [12 Millpond](fields/stage12.png) | 4.0 (+0.5) | 9/6/3/2 | `BFBBFFPBBBFFABPBFBAP` | 135 / 85 s | Use one bank to rotate and the other to intercept. Fire directly across the pond. |
| [13 Orchard Ambush](fields/stage13.png) | 4.5 (+1.0) | 8/7/3/2 | `BFFBBFFPBFFBABFPBBAP` | 145 / 95 s | Hold orchard exits against Fast pairs arriving under cover. |
| [14 Two Fords](fields/stage14.png) | 5.0 (+0.5) | 7/5/5/3 | `BPFAFPBPBAFFBBPBPBAF` | 145 / 95 s | Cover two broad fords. Shoot over the river while Armor takes the long route. |
| [15 Haystack Field](fields/stage15.png) | 4.0 (+0.0) | 9/4/5/2 | `BPBBFBPBFPBABFPBFPBA` | 125 / 80 s | Recovery. Loose haystacks offer short cover and room to collect drops. |
| [16 Willow Bend](fields/stage16.png) | 5.0 (+0.5) | 6/6/5/3 | `BFPFBFPBAFPBFPABFBAP` | 145 / 95 s | Weight defense to the east. Cover the bridge and round the west bend when rotating. |
| [17 Plough Lines](fields/stage17.png) | 5.5 (+0.5) | 6/5/5/4 | `BFBPBFPFBBAFPFAAPBPA` | 160 / 105 s | Guard individual furrows; cross the forest headland to switch lanes. |
| [18 Barnyard Siege](fields/stage18.png) | 6.0 (+1.0) | 5/7/4/4 | `FFFBFFPBFAFPBAPBABPA` | 170 / 110 s | Absorb the opening Fast rush at the compound gates, then use troughs and barns for the siege. |
| [19 Quiet Meadow](fields/stage19.png) | 4.5 (+0.0) | 8/4/5/3 | `BBPABFBPBFPBAFBPFBPA` | 135 / 90 s | Recovery. Let heavies spill from the forest into clear firing lanes. |
| [20 Riverside Stand](fields/stage20.png) | 6.5 (+1.0) | 4/6/6/4 | `FBFFBFPPBPAPFAPAFPBA` | 170 / 110 s | Finale. Move across staggered crossings with a concealed island and a southern fallback. |

## Layout adjustments

- Moved the forward HQ lintel one half-tile north on most maps that specified a single-cell gap above the enclosure. Garrison Square joins the inner lintel to its fortified north wall. Both adjustments remove one-wide dead space while retaining the protected approach.
- Twin Chimneys moves the brick shoulders one row south to leave a two-wide gap by the steel posts. Crossfire Court moves its south baffles one row south to preserve the turn around its corner walls. Willow Bend moves the lower fence one row north to keep the diagonal approach open.
- Barnyard Siege uses narrower, deeper troughs beside the gates so both farmyard entrances remain usable. Riverside Stand's bunker is two rows deep to preserve an east–west driving lane on both banks of the island.
- The roster and explicit sequence on every stage match the stage sheets. Where a prose rhythm differs from its string, the approved string is authoritative. For example, Barnyard Siege entries 1–6 are `FFFBFF`, while the middle of Riverside Stand interleaves its first Armor with Power and Fast.

## Diagnostics and compatibility

The deterministic gate covered 40 runs and 40 comparison reruns. The extended F1 matrix completed 4,160 runs, 260 reruns and three chain entries with zero blocking failures in 281 wall seconds. Steel Seam's late cleanup, spawn deferrals, HQ exposure, drop yield and friendly-fire observations are listed with stage-level indicators. These are automated findings. Native gameplay, human 1P/2P balance, controllers and frame pacing are untested for C1. [Diagnostic coverage and open flags](diagnostics.md)

The production app swept the 20-stage catalog and its wrap to stage 01, checking the terrain cache on all ten Countryside stages. App-state tests use both player counts across 10→11 and verify exact carry, environment and stage metadata. A renderer-stub test checks the warmed Countryside atlas and release of the outgoing Classic image. The sandbox also checked 18 direct-entry captures, a 120-tick rules-3 smoke on stage 11 and a packaged build containing all 20 stage files. [Campaign render output](campaign-render.log) · [Capture output](captures.log.gz) · [Focused checks](focused-checks.log)

File comparisons and compatibility specs verified stages 01 and 02, all 17 historical replay files, the six smoke pins, and tuning identities `26a231f3`, `15bc6fa1` and `cb459ac5`. Rules profile 4 is rejected. Simulation, enemy AI, tuning, the spawn formula, atlas files, palette, LUT and shaders match the integration base. [Compatibility and package output](focused-checks.log)

## Consolidated sandbox gate

Every `make check` target passed across the consolidated run and the test recovery. The consolidated invocation tested the production candidate at `54eadfc8e72f701aaa9962a6ccdd575977262d76`. One older art spec still asserted that the four new atlas pins were absent. The base correction made it assert the approved hashes, preserving the historical assertions. The full formatting, lint and test recovery at `2b47c80e58aba7fc7ffa80f13c03c77d1444a25f` passed **1,675 tests**, with zero failures, errors or pending, in 614.2 seconds. Only the spec and review documents changed after the consolidated invocation.

The sandbox used the repository's pinned Lua test and lint scripts with the installed LuaJIT C modules. The consolidated gate passed validation, artwork reproduction, 31 historical smoke runs, replay rendering and its induced faults, all environment residency checks, 28 shader checks each on desktop GL and GLES, four shader fallback probes and simulated HiDPI at 1×, 1.25×, 1.5× and 2×. [Consolidated output and test recovery](make-check.log.gz)
