# C2 campaign diagnostics

Both tiers used the frozen G7-A instrument fingerprint `849c24b8e826adfc82dcf3e16cfe8d1ea990f4f9338f81bb5053e1d43a31bcfe` and rules-3 tuning `cb459ac5`. The C1 matrix had taken 281 seconds for 4,160 cases. That established an initial 703-second estimate by case count before the 50-stage run. The later chapters include longer design budgets and more cases that reached them, and the complete run took 1,148 seconds.

| Tier | Executed coverage | Total simulated ticks | Blocking / investigation / soft |
|---|---|---:|---:|
| Gate | 100 runs and 100 reruns. Every stage in 1P and 2P, campaign seed 1, E0 HUNT, 2,400-tick limit. | 435,802 | 0 / 0 / 0 |
| Full F1 extended | 9,600 main matrix cases from 50 stages × two modes × six profile/bot combinations per mode × 16 seeds, and 800 2P-solo cases. 650 deterministic reruns on seed 1 and three configured chain entries are additional. | 47,416,936 | 0 / 130 / 46 |

The two configured E2 HUNT chains stopped on defeat. In 1P the bot entered stage 01. In 2P it advanced from stage 01 with carry, entered stage 02 and lost there. The production boundary and final-stage tests supply independent flow evidence through stage 50. I5(b), enclosure cells destroyed by enemy bullets, remains unimplemented.

[Gate report](../diag/c2/gate.md) · [Gate run data](../diag/c2/gate.lua.gz) · [Full F1 report](../diag/c2/extended.md) · [Full F1 run data](../diag/c2/extended.lua.gz) · [Coverage and identity audit](../diag/c2/matrix-audit.log)

```sh
luajit tools/campaign_diag.lua --tier=gate --out=build/g7-c2/matrix
luajit tools/campaign_diag.lua --tier=extended --out=build/g7-c2/matrix
```

The authoritative validator passed all 52 files, including the two arenas. Creative lint passed the production campaign. The legacy L5 warnings on stages 01 and 02 remain report-only. Static checks found legal brick-passable paths to the HQ for all new stages and enough initial power-up tiles. Stages 22, 28, 38 and 44 have designed dig-through routes from all three spawns. On stage 47 the two flank spawns need to dig and the center is open. [Static output](static.log) · [Terrain and compatibility audit](compatibility.log)

## Stage-specific findings

- **22 Pipe Gallery.** 83 budget expirations across the matrix and seven 1P E2 stalls. All E2 runs reached an outcome. Several lower-upgrade runs stayed at the enemy cap, with tanks still moving around the galleries. A scripted level-0 tank crossed the three pipes after opening three of the brick valves on the production map. The pipes and valves are retained for review of late cleanup and gallery rotation.
- **26 Coolant Canals.** Nine budget expirations, four under E2. Each of the four spawned all 20 enemies, with 18–19 defeated. The remaining tanks moved within or between canal banks during the traces. Catwalks and cross-water firing remain the intended routes. Late cleanup merits review.
- **28 Smelter Gate.** Two total budget expirations. In the 2P E2 HUNT timeout, seed 16 spawned all 20 enemies and destroyed 19. The Power survivor moved along the north bank. The normal InputFrame test verifies that a basic shot sequence opens the center plug and that the water windows still stop tanks. The gate and windows are retained.
- **30 Iron Works, 40 Polar Bastion and 50 Eagle's Keep.** E2 victories occurred in both modes on all three finales. Iron Works had eight budget expirations across E0 and E1, with none in E2. Polar Bastion and Eagle's Keep recorded E2 late-cleanup stalls that ended in victory or defeat, including an Armor survivor south of the winter moat. The 50-stage flow tests observe Campaign Complete on the production finale.
- **33 Pine Hollow and 39 Frozen Lake.** The 2P gate bot lost HQ at tick 590 on 33 to a Power shot and at tick 536 on 39 to P2 friendly fire. The read-only trace reproduced both outcomes and hashes. The gate spec checks the exact early outcomes and HQ hits for these two cases, and retains the original 600-tick lower bound for all other cases. [HQ destruction events](early-outcomes.log)
- **46 Siege Lines.** 88 total budget expirations, five in 1P E2. Four of those five had one Armor survivor and the fifth had two enemies remaining. All five spawned 20, and the survivors were at or north of the top steel face. The 2P E2 PAIR median among three wins was 341 seconds against 135 intended (S1). The level-0 route probe drove through all three sally-port lines without firing. The layered siege stays in the candidate with late cleanup and co-op crossing traffic flagged for review.
- **47 Twin Citadels.** The stage uses the recorded 1,200-tick / 10% H4 allowance. Max completed waits were 663 ticks in 1P and 569 in 2P. Total deferral crossed 10% in one 1P E2 case and five 2P E2 cases across four distinct seeds, so the 2P H4 finding remains. The ordinary 600-tick / 5% thresholds would have flagged four 1P and 19 2P E2 cases. Traces of the six allowance crossings found enemy tanks occupying the markers at the first deferral events. All six ended in HQ defeat, and the other runs include wins in both modes. Keep breakout timing, cumulative congestion and center-pulse defense in the design review.
- **48 Last Rampart.** All 32 2P E2 cases ended in victory, including four late-cleanup stalls. Several trace survivors were across the moat from the bot. The production InputFrame test exercised both edge bridges, the center ice bridge and a stopped approach into open water. Review the time it takes for a solo player to rotate and the clear division of co-op roles.

[Focused E2 coverage](../diag/c2/priority-e2.md) · [Focused traces](../diag/c2/priority-trace.log) · [Production route probes](route-probes.log)

Read-only traces ran 461 cases with matching checkpoint and final hashes. Enemy tanks occupied the marker at 588 of 590 first deferral events, and player tanks occupied it at the other two. [Full investigation traces](../diag/c2/investigation.log.gz)

The full report retains all 74 H4 stage/mode reports, 56 E2 H5 reports and 46 soft flags. S2 uses all 50 stages for its fit and comparison. S4 tracks HQ losses on open recovery-style maps, S5 includes the 2P-solo disadvantage, S6 records low drop yield in some late entries, and S7 reports higher friendly-fire rates, notably at the container stacks and the narrow siege ports. There were no H3, H6 or S3 reports. No roster or sequence change was needed to resolve a demonstrated structural issue. The terrain clearance adjustments are listed in the review package. [All individual flags and indicators](../diag/c2/extended.md) · [C1 findings and Steel Seam priority](../c1/closure.md)

## Per-stage bot indicators

K is `1 − mean enemies destroyed / 20`, using 16 E1 seeds per cell. Flag codes cover all profiles used by the full report. These are sandbox diagnostics for design review.

| Stage | 1P GUARD mean kills / K | 2P PAIR mean kills / K | Flag codes |
|---:|---:|---:|---|
| 01 | 4.9 / 0.76 | 15.3 / 0.24 | H4, S7 |
| 02 | 3.3 / 0.83 | 10.2 / 0.49 | H4, S7 |
| 03 | 3.4 / 0.83 | 7.8 / 0.61 | H4 |
| 04 | 5.5 / 0.72 | 13.7 / 0.32 | H4, S7 |
| 05 | 5.0 / 0.75 | 10.9 / 0.45 | H4, S4 |
| 06 | 3.6 / 0.82 | 11.1 / 0.45 | H4, S4 |
| 07 | 6.5 / 0.68 | 16.3 / 0.18 | H4, S6 |
| 08 | 13.4 / 0.33 | 18.3 / 0.09 | H4, H5, S2, S7 |
| 09 | 2.6 / 0.87 | 10.1 / 0.50 | H4, S2, S4 |
| 10 | 9.6 / 0.52 | 16.2 / 0.19 | H4 |
| 11 | 5.2 / 0.74 | 10.1 / 0.49 | H4, S2 |
| 12 | 6.8 / 0.66 | 9.9 / 0.51 | H4, S6, S7 |
| 13 | 7.0 / 0.65 | 14.2 / 0.29 | H4 |
| 14 | 6.3 / 0.68 | 9.0 / 0.55 | H4 |
| 15 | 2.5 / 0.88 | 10.4 / 0.48 | H4, S2, S4 |
| 16 | 4.9 / 0.76 | 11.0 / 0.45 | H4 |
| 17 | 3.3 / 0.84 | 10.8 / 0.46 | H4 |
| 18 | 3.2 / 0.84 | 13.6 / 0.32 | H4 |
| 19 | 3.4 / 0.83 | 14.9 / 0.26 | H4, S4 |
| 20 | 10.4 / 0.48 | 13.7 / 0.32 | H4 |
| 21 | 0.5 / 0.97 | 6.6 / 0.67 | H4, S2, S5 |
| 22 | 3.0 / 0.85 | 1.5 / 0.93 | H4, H5, S2, S5, S7 |
| 23 | 1.1 / 0.94 | 5.8 / 0.71 | H4, H5 |
| 24 | 2.1 / 0.89 | 8.6 / 0.57 | H4, S7 |
| 25 | 1.2 / 0.94 | 7.4 / 0.63 | H4, S4 |
| 26 | 9.4 / 0.53 | 14.6 / 0.27 | H4, H5 |
| 27 | 2.8 / 0.86 | 12.8 / 0.36 | H4, H5 |
| 28 | 4.2 / 0.79 | 8.0 / 0.60 | H4, H5 |
| 29 | 10.8 / 0.46 | 13.2 / 0.34 | H4, H5, S2, S4 |
| 30 | 2.9 / 0.86 | 5.3 / 0.73 | H4, S7 |
| 31 | 3.3 / 0.83 | 8.1 / 0.60 | H4 |
| 32 | 2.8 / 0.86 | 12.0 / 0.40 | H4 |
| 33 | 3.1 / 0.85 | 10.5 / 0.47 | H4 |
| 34 | 2.3 / 0.89 | 5.9 / 0.71 | H4, S5, S7 |
| 35 | 3.3 / 0.83 | 11.4 / 0.43 | H4, S7 |
| 36 | 3.3 / 0.84 | 11.9 / 0.40 | H4, S6 |
| 37 | 1.1 / 0.95 | 3.8 / 0.81 | H4, H5, S5 |
| 38 | 1.2 / 0.94 | 10.4 / 0.48 | H4, S5 |
| 39 | 3.6 / 0.82 | 11.8 / 0.41 | H4 |
| 40 | 10.8 / 0.46 | 18.8 / 0.06 | H4, H5, S2, S7 |
| 41 | 3.5 / 0.82 | 12.0 / 0.40 | H4, S2 |
| 42 | 1.9 / 0.90 | 8.9 / 0.55 | H4 |
| 43 | 0.6 / 0.97 | 3.4 / 0.83 | H4, S5 |
| 44 | 3.4 / 0.83 | 6.4 / 0.68 | H4 |
| 45 | 3.0 / 0.85 | 6.1 / 0.69 | H4 |
| 46 | 4.4 / 0.78 | 6.1 / 0.69 | H4, H5, S1, S7 |
| 47 | 3.6 / 0.82 | 7.4 / 0.63 | H4 |
| 48 | 10.1 / 0.49 | 17.6 / 0.12 | H4, H5 |
| 49 | 5.8 / 0.71 | 13.3 / 0.33 | H4, S2 |
| 50 | 9.8 / 0.51 | 18.2 / 0.09 | H4, H5, S2 |
