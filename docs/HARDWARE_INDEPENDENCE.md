# Hardware Independence Policy

Status: **owner policy, 2026-12-10** (G5 final plan approval). It applies to **all milestones**, to every plan, test, tool and acceptance document. Where an older document (for example `docs/plans/G4_PLAN.md` §19) records a narrower version of the same decision, this file prevails.

## Policy

1. **Fixed deterministic simulation, independent of render FPS.** The simulation advances in fixed 60 Hz ticks. No gameplay speed, AI decision, collision, RNG draw, timer or replay result may depend on the display refresh rate, the render frame rate, frame pacing or the window or display configuration.
2. **Display configurations.** Standard, high-refresh and mixed-refresh display configurations are all supported. Presentation advances from simulation ticks and events; `draw` only reads.
3. **No mandatory display-setting changes.** No milestone, test, tool or acceptance step may require changing the OS refresh rate, resolution, scaling, DPI or any other display setting.
4. **No mandatory hardware changes.** No step may require disconnecting a monitor or a dock.
5. **Product targets.** VSync, VRR / ProMotion compatibility and a configurable FPS limit are product targets. There is **no forced global 60 FPS cap**.
6. **Native acceptance** uses the owner's normal hardware configuration, as found.
7. **Controlled setups are optional.** A controlled configuration (a single display, a fixed refresh rate, and so on) may be offered as a diagnostic tool. It is never a mandatory workaround and never a condition of acceptance.
8. **Record observed facts, not assumed ones.** Display facts (refresh rate, resolution, scale, DPI, monitor count, VRR state) are reported as observed. Nothing is assumed from a spec sheet, and nothing is inferred from a different configuration.
9. **Preserve original verdicts and budgets.** A measurement taken on an unusual configuration never rewrites a verdict, and a performance budget is never relaxed because of a configuration. A failure stays recorded as a failure.
10. **No claim of physical validation for untested configurations.** Sandbox evidence (Linux, Xvfb, software GL) and the tests of the cadence specs show *independence of the simulation from the presentation*. They are not evidence of native rendering, frame pacing or controller behaviour on any display that was not actually used.

## How the repository enforces it

- `tests/app/cadence_spec.lua` and `tests/app/presentation_purity_spec.lua` drive recorded replays through simulated 60–240 Hz, jittered and stalled frame sequences and require the identical state hash at every tick.
- Acceptance documents under `docs/acceptance/` list no display change as a step. Display facts are a field to fill in, never a precondition.
- Benchmark and soak tools report the display they actually ran on. Display selection is automatic and never asks for a system change (the open N3 item in `docs/ROADMAP.md`).

## References

`AGENTS.md`, `CLAUDE.md`, `docs/plans/G5_PLAN.md` §11 and §12, `docs/plans/G4_PLAN.md` §19.
