# G7-F campaign balance evidence

The owner accepted the campaign balance with 7/7 native checks at `a0f435cf0deafc4b540d08d08c02b859beecf1ed` and authorized the F2 freeze. The lock, new fixtures and final evidence are in the freeze review. This page preserves the candidate comparison that preceded acceptance. [Final freeze review](final-review.md) · [Native owner acceptance](../../../acceptance/G7-macos.md) · [Draft PR #20](https://github.com/kjaniec-dev/eagle-defense/pull/20)

G7-E closed after independent review and explicit owner approval of all shipped audio. The comparison base is the guarded G7-E merge `e2c00d923d60a81d8ee6d178ed555419f9badd8c`, tree `1ef8102da6c2a56ff3810eae27af2fd684ead5f1`. The measured candidate is `bde16864396c4ce60d65b68f7a8c3c50a714d0c1`. [G7-E closure](../music/closure.md) · [Approved audio SHA-256](../music/approved-audio.sha256)

## Balance and traversal

The full comparison covers all 50 stages and both simultaneous player modes. The chapter means and stage rows report E1 difficulty index, HQ defeats, wins, lost lives, drops, pickups, timeouts, wins' median duration, late stalls and spawn deferrals. The reports use the approved design difficulty and the existing diagnostic instrument. Chapter order, enemy counts by archetype, designed finale difficulty, carrier entries 4/11/18, spawn interval, enemy caps and all simulation rules retain their approved values. [Per-stage and chapter difficulty](difficulty.md) · [Candidate matrix, flags and static paths](extended.md) · [Tuned battlefields in the real app](battlefields.png)

| Fixed F1 evidence | Baseline | Candidate |
|---|---:|---:|
| Main cases / 2P-solo cases / deterministic reruns | 9,600 / 800 / 650 | 9,600 / 800 / 650 |
| Simulated ticks, including comparison reruns and chain entries | 47,416,936 | 45,772,723 |
| Structural failures / investigation flags / soft flags | 0 / 130 / 46 | 0 / 115 / 43 |
| 1P / co-op budget expirations | 86 / 116 | 19 / 93 |
| 1P / co-op E2 stalls | 38 / 17 | 25 / 16 |
| 1P / co-op E2 H4 cases | 114 / 511 | 107 / 484 |
| 1P / co-op HQ defeats | 3,492 / 2,816 | 3,546 / 2,788 |
| 1P / co-op pickups | 1,379 / 3,176 | 1,412 / 3,220 |
| 2P-solo pickups / HQ defeats / timeouts | 58 / 723 / 10 | 51 / 732 / 8 |

Each ordinary mode has 4,800 cases. Solo bot wins stayed near their original level (428 → 427); co-op bot wins rose from 1,334 to 1,373. Shorter battles can expose HQ earlier. Solo HQ defeats increased in the Industrial and Stronghold chapters as routes opened, even as the totals for expired budgets dropped. E1 K rises across the first three chapters in both modes. Winter and Stronghold reach the same spawn interval floor, and their cover and layout affect the bot comparisons. The strongest 2P outlier is still the Industrial chapter. The disadvantaged 2P-solo profile still needs attention during human play. Armor carriers release on their first effective hit. Enabling fair hits and routes to drops preserves the existing seeded item placement and resource economy. No failed power-up placement was observed in either matrix.

| Stage | Candidate change and rationale |
|---|---|
| 08 Steel Seam | Open the middle passage. Both side plugs, both water windows, the north pillar and south splitter preserve the breach choices and interrupt the central line. A second trial moved the final center Armor onto carrier 4. It was dropped after co-op expirations rose to five, including one E2 timeout. |
| 09 Paper Walls | Three Basics make the opening easier to read. A center Armor carrier offers a drop before the denser Power entries. The thin screens and full roster stay in play. |
| 15 Haystack Field | Shift the first flank Power later and make the early center carrier Armor. Co-op gains a clearer opening and more pickup opportunities around the stacks. |
| 21 Loading Bay | Deepen the existing forward brick lintel by one half-tile. A first trial rescheduled the opening roster but reduced co-op pickup yield. The retained cover buys the defender time to rotate while leaving all eight containers and the original sequence. The opener remains a priority for solo balance. |
| 22 Pipe Gallery | Open two side service passages through the middle gallery and keep the shootable valves. Both players can take different routes. Total timeouts across all profiles fell from 83 to 48. Solo HQ defeats rose from 41 to 64 as the gallery also admits enemies sooner. |
| 26 Coolant Canals | Make both lower catwalks four half-tiles wide, aligned with clear approaches on both banks. A first trial widened only the outer edges next to water/steel lips. The final alignment brought E2 expirations from four to zero and preserved the canal crossfire. |
| 36 Snowblind | Split the consecutive Power opening and redistribute the two later carriers. The ice and canopy bands remain the challenge. Solo mean pickups rose from 0.57 to 0.72. |
| 44 Rubble Mile | Release an early center Armor carrier and defer one opening Power. The rubble field still demands deliberate clearance. In 2P, the full profile sample averaged 0.39 pickups per run, up from 0.26, and E2 H4 cases fell from 27 to 17. |
| 45 Ash Garden | Give the recovery entry a slower first left wave and redistribute the late carrier load. Co-op pickup yield improved. Solo remains sparse and needs human observation. |
| 46 Siege Lines | Widen the north flank sally ports and center crossing. Move the final Armor into the middle wave and close with a Fast tank. The ports still alternate edge, center, edge. 1P/2P budget expirations across all profiles fell from 42/46 to 4/38. Solo head-on defense still requires judgment. |
| 47 Twin Citadels | Replace the opening left Armor with Power and move that Armor to the left carrier entry 18. The two flank Armors arrive at different points in the wave. The brick walls and center pulses remain. The trial with permanent flank openings doubled flagged 2P E2 deferrals. The retained order cut total completed 2P E2 deferral ticks from 3,219 to 2,687 and the longest from 569 to 186. Five co-op E2 runs still crossed the reference allowance. |

### Steel Seam

The pre-tuning traces found 18–19 kills and the last Armor north of the seam during the four late co-op expirations. A tank could reach it by opening a brick plug, while the nearby water windows only let shots through. The new center route works at level 0 without firing. A production scenario drives InputFrames through the gap and verifies that the water and intact side plugs still block tanks. In the unchanged F1 coverage, co-op expirations fell from three to zero. Including 2P-solo, they fell from four to one. In co-op E2, H4 cases fell from eight to three and the maximum completed wait dropped from 674 to 288 ticks. Two 1P E2 seed-2 stalls remain after all enemies spawn, and the longest solo E2 no-progress interval increased from 3,856 to 5,957 ticks across both bots. The remaining cleanup tail and the new approach to HQ both belong in the native spot check. [C1 trace and carry-forward](../c1/diagnostics.md) · [Candidate flags](extended.md)

### Opening campaign chains

The fixed E2 HUNT chains reproduced the same three result hashes before and after tuning. In 1P on Opening Gate, after 18 kills and one pickup, a Basic north of HQ hit down the center on tick 5,903 while P1 was near the lower left. In 2P, Opening Gate cleared at tick 5,095 with one pickup, then a Power on the center lane of Frost Line destroyed HQ at tick 4,593. Both players were north of HQ at the time, the pair had eight kills, and the run produced no drop. The frozen opening stages retain their approved layouts and the fixture-controlled results. The C2 early gate outcomes on stages 33 and 39 stay pinned independently. Existing production state tests exercise every chapter boundary and Campaign Complete in both modes. [C2 diagnostics](../c2/diagnostics.md) · [Chain event trace](chain.log)

## Reproduction

Run from the repository root with LuaJIT. Use the reviewed integration commit for the baseline and the Draft PR commit for the candidate. The archived C2 instrument and static stage identities were used to check the first-pass baseline. The candidate reran the same matrix in disjoint stage groups and aggregated the investigation/soft flags over the full 50-stage result. The seed-1 E2 chain used the existing rule that ends on defeat. A single-process rerun of the defaults produces equivalent simulation records.

```sh
luajit tools/campaign_diag.lua --out=build/g7-f/run
luajit tools/g7_balance_report.lua /path/to/baseline/extended.lua /path/to/candidate/extended.lua
luajit tools/g4_fuzz.lua --tier=extended --rules=3 --stages=all
luajit tools/freeze_campaign.lua --check
sha256sum -c docs/evidence/G7/music/approved-audio.sha256
make check
make music-check
tools/g7_mutations.sh
```

[Baseline run data](../diag/c2/extended.lua.gz) · [Candidate run data](candidate.lua.gz) · [Instrument and coverage audit](verification.log)

## Sandbox performance

Actual LÖVE 11.5 captures ran under Linux/Xvfb/llvmpipe with the OpenAL silent driver. Across the valid stage 08, 11, 26, 28, 36 and 44 captures, draw calls peaked at 85 and canvas switches at 12, within 100/12. Each valid workload exercised pickups, shields, a fully occupied enemy field and terrain damage. The initial 1P stage 26 probe and the longer stage 41 runs retain their original failure verdicts. Stage 41 collected two pickups in the 3,600-frame run, where retained Lua heap grew by 311.3 KiB. The same setup on the integration base also exceeded the 256 KiB budget at 298.5 KiB. At 4,800 frames, the candidate recorded 294.3 KiB. The campaign switch-cycle passed both real F6 sweeps (100 switches, 11,059,056 texture bytes on each return to Classic and −0.15 KiB retained Lua heap in the focused check and +0.10 KiB in the consolidated gate). [Original performance probes](performance.log)

The structural captures used `--rules=3 --lives=5 --window=640x360 --vsync=off`. For example, `xvfb-run -a love . --stage=26 --players=2 --level=0 --perf=3600 --rules=3 --lives=5 --window=640x360 --vsync=off` runs the Industrial pickup workload under the sandbox's silent audio driver. The other representative captures use stage, level and sample-frame combinations 08/3/2400, 11/1/2400, 36/0/1200 and 44/0/1200, all in 2P.

### G7-F-01 closed under the Stage 41 exception

The owner authorized a bounded exception on 2026-12-17, subject to stability verification. One Linux/Xvfb/llvmpipe run used the real LÖVE 11.5 app and its Stage 41 2P rules-3 perf bot with automatic restarts and the OpenAL null driver. A temporary wrapper supplied four fixed simulation ticks per rendered frame and sampled the Lua heap after two full collections every 900 sampled frames. The baseline and final sample came from the existing perf capture. The run was bounded to 9,000 sampled frames and a 600-second wall timeout. It completed 36,000 simulation ticks, 11 restarts, 11 pickups and 7,008 destroyed cells. Texture memory stayed at 11,059,056 bytes at every checkpoint. [Stage 41 stability log](stage41-heap-stability.log)

Retained heap first reached +265.53 KiB at 3,600 ticks. From 7,200 through 36,000 ticks it stayed between +275.45 and +285.34 KiB and ended at +283.79 KiB, within 3.52 KiB of the 7,200-tick checkpoint despite 10 more restarts. The bounded run showed an initial increase followed by a plateau. The accelerated cadence and silent device limit this result to sandbox retention evidence. The stock report returned exit 1 with the heap overage as its sole problem.

For G7-F, the exception allows up to **320 KiB** of stable post-GC growth for the **Stage 41 (Outer Works), 2P, rules-3 retained Lua heap finding**. This ceiling covers the archived candidate peak of 311.3 KiB. The global 256 KiB threshold and every other structural budget still apply in the benchmark. The original FAIL verdicts stand. Sustained growth or a result above 320 KiB reopens F-01.

## Consolidated gate

`make check` passed with 1,821 tests and 33 historical smoke runs. The gate also verified the F6 render sweep, approved art, shader identities and fallbacks, and simulated HiDPI. The extended rules-3 fuzz covered 3,200 stage/mode/seed cases and 57.6 million ticks, plus 100 deterministic reruns. The candidate mutation suite detected all 26 changes, and the full music check reproduced every track. Those are the archived candidate results. The F-01 follow-up changed documentation and added the diagnostic record, so the consolidated gate, extended fuzz and F1 matrix were not repeated. [Full gate output](make-check.log.gz) · [Fuzz](fuzz.log) · [Mutation detections](mutations.log) · [Music regeneration](music-check.log)

## Acceptance boundaries

Before acceptance the production lock covered the two historical opening stages. The 50-stage candidate identity manifest was regenerated with `tools/freeze_campaign.lua --candidate` and checked against the candidate files. The approved art, audio, tuning, 17 historical replay files and smoke pins carried through the freeze. The Stage 41 direct app smoke reproduced `cc1e64dd` in the candidate run and became the new pin. [Final production inventory](final-review.md#production-identity-inventory)

The owner accepted the seven native checks and the balance at the documented SHA. Hardware measurements and optional scenarios were unreported. Sandbox timing was unjudged. The diagnostic runner still lacks enemy-bullet attribution for destroyed enclosure cells (I5b). [Native owner record](../../../acceptance/G7-macos.md) · [Outstanding release risks](final-review.md#release-risks-and-integration)
