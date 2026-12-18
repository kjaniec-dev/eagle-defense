# C1 campaign diagnostics

Both tiers used the G7-A instrument fingerprint `849c24b8e826adfc82dcf3e16cfe8d1ea990f4f9338f81bb5053e1d43a31bcfe` and rules-3 tuning `cb459ac5`. The two-stage G7-A extended run measured 26.090 CPU seconds. That gave an estimate of roughly 260 seconds for the complete C1 matrix before running it.

| Tier | Executed coverage | Simulated ticks | Runtime | Blocking / investigation / soft |
|---|---|---:|---|---:|
| Gate | 01–20 × 1P/2P × E0/HUNT × campaign seed 1. 2,400 tick budget, 40 runs and 40 comparison reruns. | 175,204 | 2.6 CPU s, 2 wall s | 0 / 0 / 0 |
| Extended | 01–20 × seeds 1–16 × E0/E1/E2 × 1P HUNT/GUARD and 2P HUNT/PAIR, plus the 2P-solo GUARD profile for every stage and seed. 4,160 matrix runs, 260 deterministic reruns on seed 1 and 3 E2 HUNT chain runs. | 14,654,261 | 281.1 CPU s, 281 wall s | 0 / 31 / 18 |

The extended matrix includes 3,744 C1-stage runs and 416 legacy-anchor runs. E0 is fresh entry, E1 veteran entry, E2 the endurance profile, and 2P-solo starts a level-1 P1 with P2 already out. Per-run budgets were `max(3 × target seconds × 60, 10,800)`, using each mode's own target. The configured chain was 01–20 in each mode. The 1P chain ended by defeat on 01 and the 2P chain ended by defeat on 02 after carrying from 01. The automated campaign-flow specs independently cover progression, the actual 10→11 handoff and completion at 20.

[Gate report](../diag/c1/gate.md) · [Extended report](../diag/c1/extended.md) · [Gate run data](../diag/c1/gate.lua.gz) · [Extended run data](../diag/c1/extended.lua.gz)

```sh
luajit tools/campaign_diag.lua --tier=gate --out=build/g7-c1/gate
luajit tools/campaign_diag.lua --tier=extended --out=build/g7-c1/extended
```

All new stages passed the authoritative parser, V-S, canonical placement, chapter and creative-lint checks. Initial drop space ranges from 94 to 151 eligible tiles. Steel Seam is the only new map whose routes to HQ require digging; all three canonical spawns have a route through its designed plugs. The legacy L5 warnings on stages 01 and 02 remain report-only.

## Unresolved flags and investigation

- **H4 spawn deferrals, 29 stage/mode reports.** Three repeat on the legacy maps. Every new stage crossed this heuristic in 2P, and eight also crossed it in 1P. A read-only trace replayed all 206 new-stage E2 runs with the per-run H4 flag and checked final hashes. Enemy tanks overlapped the marker at 447 of 450 first deferral events and player tanks at the other three. Stage 04 had the longest completed wait at 796 ticks in 2P. The marker contract held throughout, so the remaining concern is pacing when tanks congest the spawn lanes. [Trace results](../diag/c1/investigation.log)
- **H5 late cleanup, Steel Seam, 1P E2 GUARD seeds 2 and 8.** Both runs had spawned all 20 enemies. Each stall resolved in victory after 12,830 and 15,024 ticks. All four budget expirations in the new-stage matrix were also on Steel Seam, in 2P or 2P-solo under other profiles. Those runs had 18–19 kills and a surviving Armor on the north side. The seams were kept as designed. Their slower cleanup is the principal stage-specific review concern. [Trace results](../diag/c1/investigation.log)
- **S2 comparative outliers, stages 08, 09, 11 and 15.** Steel Seam protects the HQ while the plugs hold and exposes less of the board to the bots, which helps explain its bot-scored dip. Paper Walls and Hedgerow Run give the bots less protection afterward. Haystack Field trades enclosure cover for movement and pickup access. The comparison uses the 20 available stages. The intended recovery curve still needs play judgment.
- **S4 HQ losses, stages 05, 06, 09, 15 and 19.** GUARD often stays at its own post when it cannot line up a safe shot near HQ. The flagged maps give a human player a reason to rotate across the court or intercept farther north. HQ exposure from open lanes and destructible screens is a balance observation for the reviewer.
- **S6 drop yield, stages 07 and 12.** Red Maze logged one successful drop in the only contributing 1P E1 GUARD run past entry 18. Millpond logged nine across five 2P E1 PAIR runs past entry 18. All layout drop-space checks passed and no run flagged a failed placement. Millpond's PAIR results were weaker than HUNT's on the same roster, so the narrow bot sample provides limited evidence on pickup access.
- **S7 friendly fire, stages 01, 02, 04 and 12.** The higher PAIR stun rate on Twin Chimneys and Millpond is consistent with the shared avenue and routes around the pond. Smaller firing sectors and passing room are available, while player coordination and stun frequency in human co-op remain open.

There were no H3 or H6 reports, and no S1, S3 or S5 reports under the pinned policy. I5(b), damage to the enclosure attributable specifically to enemy bullets, remains unimplemented. All flags were retained in the report. The traces were read-only and used the original InputFrames. The findings did not change the instrument, matrix or maps.

## Per-stage bot indicators

These E1 cell results use 16 seeds each. K is `1 − mean enemies destroyed / 20`, so a larger value means fewer kills by the designated bot. The two anchor stages are included for comparison. [Full per-cell indicators and exact flags](../diag/c1/extended.md)

| Stage | 1P GUARD mean kills / K | 2P PAIR mean kills / K | Flag codes |
|---|---:|---:|---|
| 01 | 4.9 / 0.76 | 15.3 / 0.24 | H4, S7 |
| 02 | 3.3 / 0.83 | 10.2 / 0.49 | H4, S7 |
| 03 | 3.4 / 0.83 | 7.8 / 0.61 | H4 |
| 04 | 5.5 / 0.72 | 13.7 / 0.32 | H4, S7 |
| 05 | 5.0 / 0.75 | 10.9 / 0.45 | H4, S4 |
| 06 | 3.6 / 0.82 | 11.1 / 0.45 | H4, S4 |
| 07 | 6.5 / 0.68 | 16.3 / 0.18 | H4, S6 |
| 08 | 13.4 / 0.33 | 18.3 / 0.09 | H4, H5, S2 |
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
