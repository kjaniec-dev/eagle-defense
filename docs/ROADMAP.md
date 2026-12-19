# Eagle Defense — Roadmap v1.0

Each milestone goes through the same steps:
1. plan
2. owner approval
3. autonomous implementation
4. `make check` green
5. Draft PR
6. evidence package
7. independent review
8. fixes
9. native acceptance (if needed)
10. merge, **only on explicit owner authorization**

The next milestone never starts automatically.

Policy for all milestones: `docs/HARDWARE_INDEPENDENCE.md`.

| ID | Milestone | Key exit criteria | Native macOS acceptance |
|---|---|---|---|
| G0 | Project foundation (merged) | The skeleton runs; fixed-step loop and scaling work; input abstraction; the test, lint and format toolchain; CI deferred (target: company GitLab), with `make check` run locally as the gate; documentation. | Yes (launch, scaling, input smoke) |
| G1 | Core combat (accepted 2026-11-27, merged by PR #3) | Player movement, turn snapping, shooting, bullets, tank/bullet collisions, test arena, golden replays, plus the static art-direction spike (24 px vs 32 px). Plan: `docs/plans/G1_PLAN.md` (approved 2026-11-26). Tuning signed off (player 7, bullets 17/34). Art: **concept A (24 px, 640×360) approved**. | Yes (feel): **PASS** 2026-11-27, `docs/acceptance/G1-macos.md` (gamepad not tested, optional) |
| G2 | Battlefield and destruction (accepted 2026-11-28, merged by PR #4) | Cell grid, partial brick, steel, water, forest, ice, level format + loader + validator. Plan: `docs/plans/G2_PLAN.md` v1.1, **approved 2026-11-28** with clarifications C1–C6 (§19). Independent review PASS. Tuning signed off: brick strip 4 × 2 and ice slide 192 u (TUNED 2026-11-28); steel stays a fixed 2-cell strip. | Yes (feel): **PASS** 2026-11-28, `docs/acceptance/G2-macos.md` (automated: make check, smoke 6/6; manual 9/9) |
| G3 | Visual vertical slice (accepted 2026-12-06, merged by PR #5 as `94fe630`; plan: `docs/plans/G3_PLAN.md`, approved 2026-11-28 with clarifications C1–C8; R1, R2 and R3 approved) | Final-quality Classic environment, tanks, HQ, effects, lighting and bloom prototype, pixel-perfect pipeline, at the approved 24 px / 640×360 and meeting the G1 art-review requirements (ART_DIRECTION §3a). **Owner art approval gate: approved 2026-12-06** (balanced default, CRT optional and off). Performance accepted at 60 Hz with the narrow F-02 exception (G3 only, not carried into G4). | Yes (visuals on a real display): **PASS** 2026-12-06, `docs/acceptance/G3-macos.md` (final native gate at `52f3be8`: make check 718/0, smoke 13/13, shader-check 28/28; manual D1–D8 PASS) |
| G4 | Enemies and HQ defense (**accepted 2026-12-09, merged by PR #6 (squash) as `00ca8a3`**; plan: `docs/plans/G4_PLAN.md`, approved 2026-12-07 with clarifications C1–C7, §15) | 4 archetypes, spawn rotation, AI, waves, HQ destruction, stage clear, game over. Review fix pass, native findings pass and the refresh-rate independence decision of 2026-12-09 (G4_PLAN §17–§19); sandbox evidence `docs/evidence/G4.md`. Final native soak at `321aea6`: structure, simulation and workload accepted, timing FAIL and SETUP INVALID kept as recorded and closed only by the narrow **G4-only** exception D-R1 (§20). **Owner manual gameplay acceptance APPROVED 2026-12-09 at `992f9e5`**: B1–B5 and B8 PASS, B6 balance APPROVED, B7 (optional gamepad) NOT TESTED; no tuning changes (§20.5). | Optional (done: manual gameplay session, `docs/acceptance/G4-macos.md`) |
| G5 | Progression and power-ups (plan: `docs/plans/G5_PLAN.md` v3; **final plan review APPROVED WITH CLARIFICATIONS 2026-12-10** at `b46e7b2`: D1–D7 fully approved, clarifications F1–F5 and the Hardware Independence Policy recorded; **implemented** on `g5/progression-powerups` (Draft PR #8, sandbox gate green, evidence `docs/evidence/G5.md`); independent review and fix pass done; **owner gameplay acceptance APPROVED 2026-12-11 at `84726035c3b2dd2c1941106c9efde4d20198e777`**: native checks 1–6 PASS, 7 APPROVED from the art sheet only, 8 NOT TESTED (native art); artwork accepted from the independent reviewer's sandbox PNG-sheet approval, not native art validation; restart: no noticeable hitch (subjective, D-R3 not closed); balance challenging but fair; no tuning changes (`docs/acceptance/G5-macos.md`); **merged 2026-12-11 as PR #8 (squash) `6bfb3d8704379546cd27891d191a36aaa612b5b9`** on explicit owner authorisation; G5 closed) | Stars, the 6 power-ups, lives, respawn, scoring, campaign progression foundation (carry between the two existing stages). The **difficulty curve moves to G7** (D7): the G4 spawn-interval formula and accepted tuning stay. Rules-1 compatibility: all 11 legacy goldens byte-for-byte unchanged (the fixtures directory holds 14 files: the 11 legacy rules-1 goldens plus 3 rules-2 `_g5_` goldens) | Optional (done: one concise native gameplay session, `docs/acceptance/G5-macos.md`; art from sandbox sheets) |
| G6 | Local co-op (**plan v2 final review APPROVED WITH CLARIFICATIONS 2026-12-11 at `5dfb884`: D1–D10 approved, clarifications C1–C5 (`docs/plans/G6_PLAN.md` §17); implemented on `g6/local-coop`, sandbox gate green (`docs/evidence/G6.md`); Draft PR #10 supersedes documentation-only PR #9; independent implementation review and fix pass done; **owner gameplay and artwork acceptance APPROVED 2026-12-12 at `d716bff04a6ace5dc8174cf4f3cca3075f71bc49`**: native keyboard rows A1–A5 PASS, A6 APPROVED (`stun_ticks = 180` owner-approved, provenance `TUNED (owner, 2026-12-12)`), B5 PASS; **B1–B4, C1–C3 and C4 NOT TESTED** (no physical controller observed, controller models not supplied); the steady ice tint is the approved final presentation; no tuning changes (`docs/acceptance/G6-macos.md`); **merged 2026-12-12 as PR #10 (squash) `4c055af6b83381c916db28f8cf2036b0b578180b`** on explicit owner authorisation, at the reviewed HEAD `12c7bd43f710dca0d6428ea6255bbedf88a5dd15` (merged tree identical); G6 closed**) | P2, independent bindings, co-op lives and scoring and the 2P campaign carry already exist from G5 (audited, regression-verified in G6). G6 adds friendly-fire stun under a new rules profile `rules = 3` and stable local controller-slot assignment (gamepads), with one concise native co-op session. Menus, controller selection and rebinding stay G8 | **Yes (2 gamepads; rows NOT TESTED when hardware is unavailable)** |
| G7 | Campaign and AV completion (**master plan v1 `docs/plans/G7_PLAN.md` (with `docs/design/G7_CAMPAIGN.md`, `G7_ENVIRONMENTS.md`, `G7_AUDIO.md`) APPROVED WITH CLARIFICATIONS at `b9074f6` (F1–F6, §11; supersedes documentation-only PR #11); packages merge into `g7/integration` after independent review; G7-A foundation passed final independent review at `5bfd4ce`. PR #12 merged into `g7/integration` at `2db3e02a6382b8307388377bdac7f542877e595e`. G7-B1 passed final independent review at `55af958` and PR #13 merged into `g7/integration` at `95c0ff8`. G7-B2 Countryside and Industrial passed final independent review at `601edcc`. PR #14 merged into `g7/integration` at `0796c30`. G7-B3 passed independent art and technical review at `b10aaef`; PR #15 merged with the exact-HEAD guard at `b02407f`. The owner approved Countryside, Industrial, Winter and Stronghold, their RGBA hashes are frozen, and G7-B is closed. G7-C1 closed after independent review. PR #16 merged into `g7/integration` at `30da117` with the approved tree. Steel Seam is a priority human balance observation for G7-F. G7-C2 closed after final independent review. PR #17 merged into `g7/integration` at `6d154b9` with the approved tree. G7-D audio runtime and SFX passed independent technical review and PR #18 merged into `g7/integration` at `e4c5adb`. PR #19 merged at `e2c00d9` with the independently approved tree. The owner approved all SFX and music, and the shipped audio hashes are frozen. Native owner acceptance passed 7/7 at `a0f435cf0deafc4b540d08d08c02b859beecf1ed`. Campaign balance is owner-approved and all 50 production stages are locked under F2. G7-F closed on 2026-12-18 after final independent approval at `e331e24`. [PR #20](https://github.com/kjaniec-dev/eagle-defense/pull/20) squash-merged into `g7/integration` at `8d8f951` with the exact-HEAD guard and the approved tree. Final independent review approved `80d2ea2`. On 2026-12-18 the owner authorized [PR #21](https://github.com/kjaniec-dev/eagle-defense/pull/21), which squash-merged to `main` as `0091c26` using the exact-HEAD guard. The merged tree matches the approval. G7 is closed. [Evidence and closure](evidence/G7.md#g7-milestone-closure)**) | 50 levels, 5 environments, final sprites and tilesets, SFX and music, balancing, **difficulty curve** (moved from G5, decision D7) | Yes |
| G8 | Product experience (**owner native acceptance and UI/art review approved 2026-12-19**, with individual N1–N6 results unreported. Independent technical review passed for native acceptance only at `ac10737852ee21c095b7f0dd433d50c332e83669`. G8 closed with the owner-authorized guarded squash of [PR #23](https://github.com/kjaniec-dev/eagle-defense/pull/23) at `90e3603022cfe4aa5d672dc380732ada812b4f47`. [Verified closure](evidence/G8.md#g8-milestone-closure) · [Owner record](acceptance/G8-macos.md)) | Menus, player select, settings, pause, high scores, persistence, transitions, VFX accessibility, controller navigation | Overall approval. Individual results unreported. |
| G9 | Release preparation (**plan ready for owner review**. Implementation awaits plan approval and the existing physical two-pad prerequisite or explicit owner waiver. [Proposed plan](plans/G9_PLAN.md)) | Native acceptance on all 3 OSes, profiling, packaging, signing and notarization, optional Steamworks, license audit, trademark check, Steam AI disclosure, release checklist | Yes (all platforms) |

**Open release risks after G8 closure** ([G4 findings](plans/G4_PLAN.md#203-remaining-release-risks-open-required-before-release) · [G7 carry-forward](evidence/G7/f/final-review.md#release-risks) · [G8 carry-forward](evidence/G8.md#release-carry-forward))
- Final **1440p native performance validation** (no soak has yet passed at physical 2560 × 1440 with the G4 workload) and a **frame-pacing investigation** (present-dominated stalls up to 80.8 ms, missed-vsync proxy 1.017 % at 120 Hz with four displays, unattributed): required before release (G9 at the latest).
- **Benchmark display selection (N3):** benchmark sessions must select and validate their actual display and physical framebuffer automatically, without the owner changing system settings.
- **Physical controller validation** (new, G6 plan §16): gamepads were NOT TESTED natively in G0 (#11), G1 (#7) and G4 (B7). Two-controller co-op must be PASS on the owner's hardware, or explicitly waived by the owner, before G9; G6's native session (2026-12-12) recorded **B1–B4, C1–C3 and C4 NOT TESTED** rather than claiming it, so every physical-controller scenario stays an open pre-release requirement. **Known limitation, preserved:** LÖVE 11.5 identifies a pad by model, not by unit, so identical-model pads may swap slots when re-plugged in the opposite order.
- **Stage-restart hitch and native pacing** (D-R3): the G5 owner's subjective report found no noticeable restart hitch. The G8 same-environment 09→10 sample regressed in peak update and peak frame time and remains an open native observation. **Tank-motion judder** (D-R4) awaits native observations with optional Smooth tanks. The five-tick catch-up cap and dropped-time accounting stay in force (D-R2). [G8 timing evidence](evidence/G8.md#preparation-and-runtime-measurements)
- **Native audio devices:** the owner's G7 N7 audio row passed. Latency, output-device changes and other configurations remain open where unobserved. [G7 native acceptance](acceptance/G7-macos.md)
- **Historical exceptions and budgets:** G3 F-02 and G4 D-R1 retain their original scope. G7 F-01 covers stable retained Lua heap up to 320 KiB for the recorded Stage 41 2P rules-3 workload. The global 256 KiB heap threshold and archived verdicts remain in force. [G7 F-01 record](evidence/G7/f/README.md#g7-f-01-closed-under-the-stage-41-exception)

## G0 — exact implementation plan

**Branch:** `g0/foundation`, delivered as one Draft PR.

1. **Repository hygiene**
   - `.gitignore`: `.rocks/`, `build/`, `dist/`, `.serena/cache`, `*.love`, OS junk.
   - `.editorconfig`, `stylua.toml`, `.luacheckrc`.
   - `LICENSE` (PolyForm Noncommercial 1.0.0, code) and `NOTICE.md` (proprietary content, third-party notices) (Q-G0-3).
   - `assets/PROVENANCE.md` and `assets/manifest.lua` (initially empty).
2. **Bootstrap**
   - `conf.lua`: identity `eagle-defense`, version 11.5, a resizable 1280×720 window, highdpi, vsync, and the unused `physics` module disabled.
   - `main.lua` only `require`s `src/app`.
3. **Core** (pure Lua, unit-tested)
   - `core/loop`: fixed-step accumulator. It is driven by an injectable clock so it can be tested without LÖVE.
   - `core/rng`: xorshift32 with seed, serialize and restore.
   - `core/events`: an event queue.
   - `core/statemachine`: explicit `enter`/`exit`/`update`/`draw` and transition validation.
   - `core/serialize`: canonical Lua-literal writer plus a non-executing parser.
4. **Rendering foundation**
   - `render/viewport`: a 640×360 canvas with integer scale and letterbox computation (pure function, unit-tested), plus window resize and fullscreen toggle (Alt+Enter / F11).
   - `render/debug_overlay` (F3).
   - **No final art.** A clearly labelled `PLACEHOLDER` test pattern (grid + 13×13 field outline) is used to verify pixel-perfect scaling.
5. **Input abstraction**
   - `input/bindings`: data tables for P1 and P2 keyboard plus gamepad defaults.
   - `input/mapper`: raw device state → per-player actions → `InputFrame`, with last-pressed-wins direction resolution and stick-to-4-way conversion. Pure functions, unit-tested.
   - `input/devices`: the thin LÖVE adapter, including hot-plug.
6. **App states**
   - `boot` → `sandbox`. The sandbox is a debug scene: a placeholder square moved by P1/P2 input. It proves the input → fixed-tick → render path. **It is not gameplay.**
   - `--smoke=N` CLI flag: run N ticks, write a canvas PNG to the save directory, then quit with exit code 0.
7. **Tooling**
   - `Makefile` targets: `bootstrap`, `fmt`, `fmt-check`, `lint`, `test`, `smoke`, `love`, `check`, `evidence`.
   - `tools/bootstrap.sh`: luarocks into `.rocks/`, and StyLua with SHA-256 pinning.
   - `tools/check_boundaries.lua`: the sim/core purity scan.
   - `tools/check_assets.lua`: manifest coverage (it trivially passes at first).
   - `tools/build_love.sh`: the `.love` artifact plus SHA-256.
   - `tools/evidence.sh`: builds a tar.gz containing the SHA, diff, test/lint output, smoke screenshot, summary template and `SHA256SUMS`.
8. **Tests:** busted specs for loop (frame-rate independence: the same tick count for 30/60/144 Hz frame sequences), rng (known sequence plus round-trip), statemachine, serialize (including malicious input rejection), viewport math, input mapper and the boundary scan.
9. **CI:** deferred by the owner on 2026-11-26. The target is the company GitLab with self-hosted runners. `docs/CI.md` holds the pipeline contract (`make bootstrap && make check`). A GitHub Actions workflow was drafted and then removed.
10. **Docs:** README (run, test, controls), AGENTS.md, CLAUDE.md, this roadmap, `docs/CI.md`, `docs/acceptance/G0-macos.md`.

**G0 acceptance criteria**
- `make check` passes in the sandbox.
- ~~CI passes on the self-hosted runner~~. **CI is deferred** (owner, 2026-11-26). `make check` passing locally is the gate, and its output goes into the evidence package. The CI pipeline will be added on the company GitLab.
- `love .` opens a window showing the scaled test pattern; P1 (WASD/Space) and P2 (arrows) move the debug markers; Alt+Enter toggles fullscreen; F3 shows the overlay.
- The macOS checklist is executed by the owner.

**G0 decisions** (owner accepted the defaults on 2026-11-26)

| # | Topic | Decision |
|---|---|---|
| Q-G0-1 | Runner hosting: where, which labels, and should the macOS runner be the owner's Mac? | **CI deferred** (owner, 2026-11-26). For now we test locally with `make check`. CI will run on the company GitLab with self-hosted runners. |
| Q-G0-2 | Public repo + self-hosted runner: make it private, or restrict triggers? | No GitHub runner will be used, so the runner risk is gone. The repo **stays public** (owner, 2026-11-26) under the Q-G0-3 license. |
| Q-G0-3 | Source license | **PolyForm Noncommercial 1.0.0** for source code. Game content (`assets/`, `levels/`, name and logo) is proprietary, all rights reserved. The repo stays **public** (owner, 2026-11-26). See `NOTICE.md`. |
| Q-G0-4 | Move the static art spike into G1? | Yes |
