# G7-F final freeze review

**G7-F final independent review approved and integration closure verified.**

PR #20 records the exact head and tree for independent review. The evidence commit carries the gate results. Its parent is the revision used for the consolidated retry. [PR #20](https://github.com/kjaniec-dev/eagle-defense/pull/20)

| Revision | Commit | Tree |
|---|---|---|
| PR comparison base, `g7/integration` | `e2c00d923d60a81d8ee6d178ed555419f9badd8c` | `1ef8102da6c2a56ff3810eae27af2fd684ead5f1` |
| Native owner acceptance, PASS 7/7 | `a0f435cf0deafc4b540d08d08c02b859beecf1ed` | `2ce180930bf0c91d9dea398154535c63d364d816` |
| Freeze implementation | `4ec89f3c3147d74c89ee941e73e909a6150db242` | `ae018283f897da03f5186f12d566791162d4c8c9` |
| Freeze with corrected render-check measurement | `dd5f32ac84e7bfe04e2dd885666b1d6477dd0452` | `095af224f7d07ff04286230772bc3c391411750a` |

The owner approved campaign balance and authorized the F2 freeze at the acceptance commit. N1 Classic, N2 Countryside, N3 Industrial, N4 Winter, N5 Stronghold, N6 Co-op and N7 Audio passed. Hardware measurements, physical-controller results and optional scenario results were unreported. [Native owner record](../../../acceptance/G7-macos.md)

## Production identity inventory

Campaign v1 locks stages 01–50 with 50 file SHA-256 values and 100 player-count-specific stage IDs. The 48 added rows match the accepted candidate manifest, and the two existing lock rows remain byte-identical. The lock also records each stage's name and environment. Its SHA-256 is `70a0fb7e78d7e93965ad1fc705e191826113f874a4907110e8454e2d876d27e2`. Production validation requires the full 50-stage catalog, in order, and checks the on-disk files against the entire lock. The accepted candidate manifest is retained as historical evidence. [All 50 production rows](../../../../tests/fixtures/campaign_v1.lock.lua) · [Approved candidate manifest](../../../../tests/fixtures/campaign_v1.candidate.lua)

The freeze changes no stage file, gameplay runtime, art, shipped audio or tuning data relative to native acceptance. All 17 historical replay files and six historical smoke pins match their approved bytes, and the 64 WAVs and 13 OGGs match the approved SHA-256 inventory. The three tuning IDs are `26a231f3`, `15bc6fa1` and `cb459ac5`. [Frozen replay manifest](../../../../tests/fixtures/replays.sha256.lua) · [Frozen G6 manifest](../../../../tests/fixtures/replays_g6.sha256.lua) · [Smoke pins](../../../../tools/lib/smoke_expect.sh) · [Approved audio inventory](../music/approved-audio.sha256)

## New replay and smoke identities

All four new fixtures use replay format 1, rules 3 and tuning ID `cb459ac5`. Each uses the stage seed derived from fixed campaign seed 1 and has 1,200 ticks and 20 checkpoints. The input generator used the existing stage bot. Each sample recorded combat and terrain destruction, and Stage 47 recorded a pickup. All four samples ended in progress. [Input generator](../../../../tools/gen_g7_replay_inputs.lua) · [Replay specs](../../../../tests/sim/g7_golden_spec.lua)

| New fixture | Players | Stage ID | Stage seed | Final state hash | File SHA-256 |
|---|---:|---|---:|---|---|
| [stage13_g7_countryside](../../../../tests/fixtures/replays/stage13_g7_countryside.lua) | 1 | `27a60248` | 1633293361 | `c852cf81` | `0f7f97828bc780e0abf1a105c0833a81df34ec27f5591e28a83f8ab20e251618` |
| [stage28_g7_industrial](../../../../tests/fixtures/replays/stage28_g7_industrial.lua) | 2 | `1c8f9994` | 2429758561 | `568ad32e` | `bc31a64abdaa525b39e73fe51fc11e756ec996fd37dfa00d9164823f1628c14a` |
| [stage32_g7_winter](../../../../tests/fixtures/replays/stage32_g7_winter.lua) | 1 | `773de15d` | 40633899 | `8ca46ad0` | `0818c52d2120cd2a6b0dd27f1494534485dee8e7e24a0c189fab484d3ab261e7` |
| [stage47_g7_stronghold](../../../../tests/fixtures/replays/stage47_g7_stronghold.lua) | 2 | `19b552dc` | 3425550542 | `764c1eb8` | `c61bbb4cdc216a119eaef42206491fd1f83f94bafcb9bdb5b15e8f6bea1a442b` |

The new smoke entry runs Stage 41 (Stronghold), 2P rules 3, at the first configured window size with post-processing and audio on. Its tick-120 identity is `p1=744,2816 p2=2328,2816 hash=cc1e64dd`. The app-state spec also checks the Stronghold environment and rules profile. [Smoke harness](../../../../tools/smoke.sh) · [Stage mode spec](../../../../tests/app/stage_mode_spec.lua)

Only these four files were generated. Checkpoint generation used the repository tool.

```sh
luajit tools/gen_g7_replay_inputs.lua
luajit tools/update_goldens.lua tests/fixtures/replays/*_g7_*.lua
luajit tools/update_goldens.lua --check
```

## Validation

The final consolidated `make check` passed on Linux aarch64 with Xvfb, software OpenGL and silent audio drivers. It reported **1,884 tests with zero failures**, zero lint warnings or errors across 508 files, all 34 smoke runs including the new Stage 41 pin, 52 validated level files, the complete campaign lock, and passing art, audio, render, shader and simulated HiDPI checks. The production cycle passed 100 switches with 11,059,056 texture bytes on each return to Classic and +0.10 KiB of settled Lua heap. The native evidence is the owner acceptance record above. [Full final gate log](final-make-check.log.gz)

Focused validation passed 102 specs. Isolated regeneration reproduced all four golden files byte for byte. All 27 mutations were detected, including a missing late-stage lock row and a disabled production completeness rule. [Focused check output](final-focused.log)

The first consolidated attempt stopped at the production environment cycle's combined texture and heap assertion. In a six-sweep diagnostic, texture usage stayed at 11,059,056 bytes. The first-collection heap rose by 401.81 KiB between two checkpoints, while the fourth-collection counts at those checkpoints differed by 4 KiB. One collection could leave allocations reachable through pending finalizers and oversized LuaJIT string-table storage. The production-cycle sampler now uses consecutive equal post-collection counts and fails if it cannot settle within 64 collections. It retains the full two-sweep workload, exact texture equality and the 256 KiB heap limit. A real-finalizer regression failed with the single-collection sampler and passed with the correction. A live 400 KiB allocation still exceeded the budget. The change is confined to review tooling and its regression test. [First gate attempt](final-make-check-first.log.gz) · [Cycle investigation and verification](final-cycle-check.log)

The original extended F1 matrix and extended fuzz cover the same gameplay inputs and instruments as the frozen revision. The archived results cover 10,400 F1 runs and 650 deterministic reruns with no blocking failures, and 57.6 million fuzz ticks with 100 deterministic reruns. The archive audit matched all 50 stage SHA-256 values, the stage IDs used by every run, and the instrument fingerprint. The earlier full soundtrack regeneration applies to the same frozen audio byte inventory. [Candidate verification](verification.log) · [Extended F1 results](extended.md) · [Extended fuzz](fuzz.log) · [Full music regeneration](music-check.log)

## Release risks

F-01 remains scoped to the Stage 41 2P rules-3 retained-heap finding, with the 320 KiB ceiling on stable post-GC growth and the benchmark's global 256 KiB threshold in force. Its archived FAIL verdicts stand. The native 1440p workload, frame-pacing investigation, benchmark display selection, restart hitch, presentation interpolation, five-tick catch-up limit and physical-controller validation carry forward under the approved plan. Native audio-device observations are limited to the reported N7 result. [F-01 closure](README.md#g7-f-01-closed-under-the-stage-41-exception) · [G7 release risks](../../../plans/G7_PLAN.md#74-release-risks-preserved-unchanged-still-open) · [Roadmap](../../../ROADMAP.md)

## Integration closure

On 2026-12-18, final independent review approved PR #20 at the exact HEAD below. GitHub squash-merged it into `g7/integration` using `gh pr merge --squash --match-head-commit` under T4/F6. The fetched merge commit has the expected parent and its full Git tree matches the independently approved tree. [Merged PR #20](https://github.com/kjaniec-dev/eagle-defense/pull/20)

| Verification | SHA |
|---|---|
| Approved HEAD | `e331e247d880084501c17eab50d7b488947769a3` |
| Approved and merged tree | `4d9eec799c37e89a54319bfdfceb4e3989dad91d` |
| Integration base and squash parent | `e2c00d923d60a81d8ee6d178ed555419f9badd8c` |
| G7-F squash commit | `8d8f951fd4125f4f75db985c03f8ba55f3183071` |

The final integration PR reused the consolidated gate from `dd5f32ac84e7bfe04e2dd885666b1d6477dd0452`. The diff from that revision contains only documentation and archived evidence. The owner separately authorized the guarded merge into `main`. [Full final gate log](final-make-check.log.gz) · [G7 milestone closure](../../G7.md#g7-milestone-closure)
