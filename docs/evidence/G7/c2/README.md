# G7-C2 independent review package

The campaign content tested in the sandbox is `64678d317212a8775805565b4a62c75c5f185d4f` (tree `ae5addef247215839fd98562a8edd3e1416b7293`). The consolidated gate uses `9e987bc1011640df66c8fda04b1ed14a8de7762f` (tree `f83d74d786360593f2c4b0b78b461837708831e3`), which also verifies two legitimate early HQ defeats. The base is `g7/integration` at `30da117799b2454ef5df2308e5a23170ebd79293` (tree `c2095e15ca9ca59bdb115eefd00fea8a41ea3674`). The Draft PR body records the exact review HEAD and tree including evidence. [C1 closure](../c1/closure.md)

The campaign spans 50 original stages. The 30 stages in this package follow the approved Industrial, Winter and Stronghold progression, including the recovery stages and chapter finales. The candidate manifest pins the level bytes and both player-count identities for review under F2. [Candidate manifest](../../../../tests/fixtures/campaign_v1.candidate.lua)

## Battlefield overview

The sheets crop the 312 × 312 battlefield from the real app's 640 × 360 canvas at tick 1. Individual renders include the HUD. All captures use rules 3, 2P, Balanced post and 1× scale under Linux aarch64, LÖVE 11.5, Xvfb and Mesa llvmpipe. [Capture hashes](captures.sha256)

![Industrial stages 21–30](industrial.png)

![Winter stages 31–40](winter.png)

![Stronghold stages 41–50](stronghold.png)

## Stage order and intended challenge

Difficulty, terrain modifier and intended times are design targets. Rosters and sequences use B (Basic), F (Fast), P (Power) and A (Armor). Carrier columns give the archetypes at entries 4, 11 and 18 in that order. [Approved campaign design](../../../design/G7_CAMPAIGN.md)

| Stage and render | D (TM) | Roster B/F/P/A | Sequence | Carriers | 1P / 2P target | Tactical intent |
|---|---:|---|---|---|---|---|
| [21 Loading Bay](fields/stage21.png) | 5.0 (+0.5) | 9/3/5/3 | `BPBBFPABBPBFAPBBFPBA` | B / B / P | 145 / 95 s | Learn permanent cover by clearing container skins. Solo can hold the central aisle. Partners can advance along parallel aisles and rotate at the cross-lanes. |
| [22 Pipe Gallery](fields/stage22.png) | 5.5 (+0.5) | 6/5/6/3 | `BPBFFPBBPAPFFFABPPAB` | F / P / P | 145 / 95 s | Use cover at the pipes and shoot the valves to open a route. Partners can cover separate galleries against the Power snipers. |
| [23 Foundry Floor](fields/stage23.png) | 6.0 (+0.5) | 6/4/6/4 | `BPBPFBAAPFBPFBPAAFBP` | P / B / F | 160 / 105 s | Work the narrow furnace lanes and fire across coolant. One player can intercept at a channel end while the other shoots across the opposite bank. |
| [24 Container Maze](fields/stage24.png) | 6.5 (+0.5) | 4/6/6/4 | `FBFPFAPFBPAFPBFAPBPA` | P / A / B | 160 / 105 s | Cut a path through stacked containers as pressure builds. Partners enter from opposite corners and open shortcuts between them. |
| [25 Shift Change](fields/stage25.png) | 5.5 (+0.0) | 5/6/6/3 | `FPFBPFAPFBBPFAPFBAPB` | B / B / A | 135 / 90 s | Recovery. Use the posts to break line of sight and rejoin quickly across the open hall. The middle screen gives a solo player a fallback. |
| [26 Coolant Canals](fields/stage26.png) | 6.5 (+0.5) | 5/4/7/4 | `PBPFPBAPFBPAFPBAPBFA` | F / P / B | 160 / 105 s | Rotate across staggered catwalks. In co-op one player can hold a crossing while the other fires into the next island over the water. |
| [27 Gantry Cross](fields/stage27.png) | 7.0 (+1.0) | 4/5/6/5 | `BFPAFPABPBFBAFPAPPAF` | A / F / P | 180 / 115 s | Choose a quadrant and open brick hatches as required. Partners can fight in adjacent sectors before regrouping along the arms. |
| [28 Smelter Gate](fields/stage28.png) | 7.5 (+1.0) | 3/6/6/5 | `ABFAPFAPFBPFAPFAPFBP` | A / P / F | 180 / 115 s | Hold the four-half-tile center gate against early Armor. A co-op partner can fire through either water window while the other holds the approach. |
| [29 Yard Lights](fields/stage29.png) | 6.0 (+0.0) | 5/5/6/4 | `BPFBPAFBPFAPBFPABAFP` | B / A / A | 150 / 95 s | Recovery. The capped HQ buys reaction time. Keep both flanks in reach and tag the two Armor carriers before the finale. |
| [30 Iron Works](fields/stage30.png) | 8.0 (+1.0) | 2/6/6/6 | `FBAPFAFPAPPAFFAPPAFB` | P / P / A | 190 / 125 s | Finale. A ring road reaches the shell doors, and the quench ponds allow cover fire inside. Partners can divide the inside and outside approaches. |
| [31 First Frost](fields/stage31.png) | 6.0 (+0.5) | 6/5/5/4 | `BFBBPFABPFBAPFBAPFPA` | B / B / F | 160 / 105 s | Learn the slide on separate ice patches with dry recovery space. Side patches let partners practice or engage independently. |
| [32 Skating Line](fields/stage32.png) | 6.5 (+1.0) | 5/7/4/4 | `FFBAFFPBAFFPBAFPBBPA` | A / F / B | 170 / 110 s | Fast pairs cross the full-width rink. Use piers of brick to stop a slide, or split the rink in co-op and shoot along separate lanes. |
| [33 Pine Hollow](fields/stage33.png) | 7.0 (+1.0) | 4/6/5/5 | `FPFBAFPFABPFABPFABPA` | B / P / B | 180 / 115 s | The central hollow has clear shots. Guard its exits or use the ice paths to intercept under the pines from both sides. |
| [34 Frozen Locks](fields/stage34.png) | 7.5 (+1.0) | 4/4/7/5 | `PBPPAFPBAPFABPFAPBFA` | P / F / B | 180 / 115 s | Cross from the outer lock bridges to the center bridge. Rotate between the two approach lanes and fire across the water. |
| [35 Thaw Channel](fields/stage35.png) | 6.0 (+0.5) | 5/6/5/4 | `BFBAFPBFPABFPFAPBAFP` | A / B / A | 160 / 105 s | Recovery. Fight from two dry banks and rotate on the ice bridge or around the ends. Preserve open cross-channel shots. |
| [36 Snowblind](fields/stage36.png) | 7.5 (+1.0) | 3/5/7/5 | `BPPAPFFBPAPBFAAAPPFF` | A / P / P | 180 / 115 s | Read shots leaving the pine belts. Partners can work the dry edges in parallel while a solo player alternates cover and clear firing strips. |
| [37 Glacier Steps](fields/stage37.png) | 8.0 (+1.0) | 3/4/7/6 | `PBAPFAPBAPFAPFAPBAPF` | P / F / A | 190 / 125 s | The western ice stairs face the Armor lane. The eastern moraine gives a co-op partner a drier route with breakable cover. |
| [38 Whiteout Ridge](fields/stage38.png) | 8.0 (+1.0) | 2/7/5/6 | `FFBFAFPAFPAFPAFPABPA` | F / A / B | 190 / 125 s | Intercept the Fast opening rush as the brick saddles breach. Hold the lower edge of the ice apron and split the saddles in co-op. |
| [39 Frozen Lake](fields/stage39.png) | 7.0 (+0.5) | 4/5/6/5 | `BPFABPFAPBAFPFABPAFP` | A / A / A | 170 / 110 s | Recovery. Use the frozen lake for deliberate long slides and clean shots. The open shore gives partners room to collect and rotate. |
| [40 Polar Bastion](fields/stage40.png) | 8.5 (+1.0) | 1/6/7/6 | `FPFAPFAPFBPAFPAFPAPA` | A / P / A | 190 / 125 s | Finale. Defend two bastion gates below three icy moat bridges. Partners can split the gates and fall back across the glacis. |
| [41 Outer Works](fields/stage41.png) | 7.0 (+0.5) | 4/6/4/6 | `BFABFAPFABAFPAFPBAFP` | B / A / A | 180 / 120 s | Follow the offset breaches or make new ones in the three ramparts. One player can dig ahead while the other holds the southern breach. |
| [42 Burnt Causeway](fields/stage42.png) | 7.5 (+0.5) | 3/5/6/6 | `AFFPBPAPBAFFPFPAPBAA` | P / F / B | 180 / 120 s | Hold the central causeway and rotate over the moat bridges. In co-op a partner can screen the thicket route against concealed flank fire. |
| [43 Ember Ward](fields/stage43.png) | 8.0 (+1.0) | 2/5/7/6 | `PFPAPFAPBAPFAPFABFPA` | A / P / F | 190 / 125 s | Use alternating bastion shadows for firing positions. Partners cover separate approaches into the ward. |
| [44 Rubble Mile](fields/stage44.png) | 8.5 (+1.0) | 2/4/7/7 | `BAPPAFPAPFAPBAFPAFPA` | P / A / F | 205 / 135 s | Dig through thin rubble and regroup in the craters. In co-op one player can contain the eastern Armor lane while the other opens a route. |
| [45 Ash Garden](fields/stage45.png) | 7.0 (+0.5) | 4/4/6/6 | `BPFABPAFPBAPFABPFAPA` | A / A / A | 180 / 120 s | Recovery. Sweep around the open fountain court and use its gates for crossfire. Three Armor carriers prepare the next siege. |
| [46 Siege Lines](fields/stage46.png) | 8.5 (+1.0) | 2/5/6/7 | `FPAFAPBAFPAFPABPAFPA` | F / A / F | 205 / 135 s | Follow the alternating ports under layered fire. Partners can cover different ports and rotate across each gallery. |
| [47 Twin Citadels](fields/stage47.png) | 9.0 (+1.0) | 0/6/7/7 | `FAAFPPPAAFAPFPAPAPFF` | F / A / P | 205 / 135 s | Absorb the open center pulse while the flanks dig out of their citadels. Partners can assign center interception and breakout cleanup. |
| [48 Last Rampart](fields/stage48.png) | 9.0 (+1.0) | 0/5/7/8 | `PAFAPAFPAPFAPAFPAPFA` | A / F / P | 215 / 140 s | Watch the central ice causeway and two outer bridges. One player can rotate across the rampart's southern defensible line while a partner intercepts at a bridge. |
| [49 The Long Watch](fields/stage49.png) | 8.0 (+0.5) | 1/6/6/7 | `BFPAFPAFPAAFPAFPAAFP` | A / A / A | 195 / 125 s | Recovery. Use the monument and low ruins to break sightlines. All three carriers are Armor for the final resupply. |
| [50 Eagle's Keep](fields/stage50.png) | 10.0 (+1.5) | 0/5/6/9 | `FPAAFPAPFAAPFAPAFAPA` | A / A / A | 245 / 160 s | Campaign finale. Fight across two ice bridges and the crenellated curtain, then defend the bailey's paired side gates against the nine-Armor roster. |

## Layout adjustments

All 30 rosters, sequences and carrier triples match the approved sheets. The explicit sequence governs where a prose rhythm names a different slot. Clearance, the legal spawn throat and the fixed HQ enclosure guided coordinate choices.

- **Industrial.** The bay bollards and gallery dividers leave two-half-tile circulation gaps. Foundry Floor moves the hopper north to preserve a route between it and the furnace. Container Maze spreads the lower container wall from the middle stacks. Coolant Canals widens the northern center crossing to four half-tiles and places the splitter on the lower canal's shoreline to remove a dead-end turn. Gantry Cross shortens the southern arm and side baffle. Smelter Gate keeps one four-half-tile brick plug and two shot-only water windows. Its southern splitter is one row deep so it leaves room to turn toward HQ. Yard Lights shifts the steel cap and lintel north together. Iron Works shifts the shell's south face up one row and uses a thin HQ lintel to keep both the outer corridor and the enclosure approach open.
- **Winter.** Skating Line spaces the rink boards away from the stop pillars and the outer screens. Frozen Locks shifts the post and screens clear of the top bridge exits. Glacier Steps spaces the risers and moraine fragments to preserve driveable gaps. Frozen Lake moves the shoreline pillars one column inward. Polar Bastion moves the bastion face north one row so the retreat lane opens behind the wall. The two gates, three ice bridges and ice glacis still shape the approach.
- **Stronghold.** Outer Works retains the three four-half-tile ramparts and offset openings. Burnt Causeway moves the gatehouse north one row. Rubble Mile uses a mirrored arrangement of thin fragments and the designed western and central craters, with a matching eastern crater. The central strip is deliberately dense and destructible. Siege Lines recesses the outer sections of the third steel face by a half-tile row so tanks can turn at the edges of the second gallery. Its ditch still has the two side ports. Twin Citadels leaves the center lane open and spaces its upper screens two half-tiles clear of the walls. Last Rampart nests the steel cap in the foot of the rampart above the brick lip. The two edge bridges flank the ice causeway, with open ground for crossfire between moat and rampart. Eagle's Keep joins the inner lintel to the enclosure to remove the one-half-tile gap, keeping both side exits and both ice bridges.
- Lintels on the other stages sit far enough above the HQ enclosure for a turning lane. The new-stage mix stays within the approved tolerance throughout. [Terrain composition, initial drop space and dig routes](compatibility.log)

## Campaign flow and compatibility

Production-file scenarios cover direct entry and both identities for every stage in 1P and 2P, F6 through the whole catalog, Shift+F6 through all five chapters, rejection of stage 51 and the 50→01 wrap. The four boundary scenarios exercise tally and continue through the normal outcome path. They compare exact lives, score, upgrade, lifetime kills and pickups in the result, session, recording and new world, including a 2P carry with P2 already out. The stage-50 scenario drives the victory deadline and observes Campaign Complete in both modes. These boundary tests exercise progression independently of combat outcomes in the diagnostic chains. [App scenarios](../../../../tests/app/dev_selectors_spec.lua)

The renderer-stub tests warm the incoming production atlas before the tally continues. After install they check both terrain batches, the outgoing atlas and quad release, and old cache and canopy release at all four boundaries. The production LÖVE render check draws every stage and compares 40 non-Classic terrain caches against their active atlases. It also checks the historical draw path at the legacy stages and rejects the induced stale-cache fault. Audio transition work belongs to later packages. [Production render sweep](campaign-render.log) · [Resource tests](../../../../tests/render/env_spec.lua)

InputFrame scenarios on the production maps show basic shots opening the only tank gate on stage 28, the 192-unit post-release slide on stage 32, and passable bridge routes with an impassable moat on stage 48. [Battlefield scenarios](../../../../tests/sim/campaign_battlefields_spec.lua)

Stage 01 and 02 files, 17 historical replay files, six historical smoke pins, approved artwork hashes, simulation, enemy AI, tuning and spawn formula match the integration base. Both candidate and historical manifests verify. The packaged build includes all 50 production levels. [Compatibility checks](compatibility.log) · [Package verification](package.log)

## Rendering the production catalog

All 100 direct-entry smoke runs used the real app and reached a 640 × 360 frame with zero presentation mismatches. The separate real-app F6 probe ran two complete sweeps and returned to 11,059,056 resident texture bytes after each sweep. Lua heap changed by −0.45 KiB after collection. Both terrain batches used the active environment texture at every stage and the shared LUT kept the same handle. [Direct-entry output](direct-entry.log.gz) · [Capture output](captures.log.gz) · [F6 sweep and residency output](campaign-render.log)

## Dense-terrain performance

Two 2,400-frame, 2P rules-3 LÖVE probes per stage exercised fresh entry and a developer entry with five lives and level 2. Stages 41 and 44 started at 34.0% and 28.7% brick respectively. In the sampled workload they destroyed hundreds of terrain cells while remaining at or below 62 draw calls and 12 canvas switches per frame, within the 100 and 12 structural budgets. Texture memory stayed stable. The reports retain a failing workload verdict because the bot dropped power-ups but collected none. Timing was unjudged under llvmpipe. [Full performance probe reports](dense-terrain-perf.log.gz)

| Stage | Maximum draw calls | Maximum canvas switches | Destroyed cells, fresh / veteran |
|---|---:|---:|---:|
| 41 Outer Works | 62 | 12 | 688 / 648 |
| 44 Rubble Mile | 62 | 12 | 768 / 808 |

## Diagnostic evidence

The structural gate covered 100 cases and 100 reruns. The F1 matrix completed 10,400 distinct cases and 650 reruns with zero structural failures. Both configured chains ended in defeat before completing the campaign. The reports preserve H4, H5 and all soft flags, plus targeted traces for late cleanup and spawn congestion. [Diagnostic coverage and open findings](diagnostics.md)

## Consolidated sandbox gate

`make check` exited 0 with **1,688 tests passed** and zero failures, errors or pending cases. Formatting, Lua and shell lint, authoritative level validation, asset reproduction, all 31 smoke runs, replay rendering and induced fault checks, desktop GL and GLES shader checks, production resource checks and simulated HiDPI passed. The sandbox used the repository's pinned test and lint scripts with the installed Lua C modules. The rerun kept tool-path overrides local to the outer Make invocation so the platform-isolation tests exercised the normal Makefile paths. [Full consolidated log](make-check.log.gz)
