@AGENTS.md

# Claude-specific notes

The owner designated Codex GPT-6.2 High as the primary implementation developer at the G7-A handoff. The G5 model decision below is historical.

## Model policy for subagents (owner preference)
- **Default:** Opus for architecture, gameplay simulation, reviews and anything touching invariants.
- **Fable 5.2:** shader work (GLSL post-processing, lighting, bloom, CRT) and shader debugging.
- **Sonnet:** acceptable for bounded, low-risk work such as research summaries, mechanical refactors, doc formatting, level-data validation scripts and test-fixture boilerplate.
- **G5 Fast Track (owner decision, 2026-12-10):** Sonnet is the primary developer for G5 WP0–WP9, with focused tests and autonomous implementation and no separate Opus gates for WP1 or WP4. Escalate to Opus only for a genuinely difficult technical blocker. The consolidated independent review is done outside this repository by the owner's reviewer.
- When delegating, give the subagent the relevant doc sections and module boundaries, and verify its output yourself before reporting.

## Environment
- In the sandbox, LÖVE runs headless with `xvfb-run -a love . --smoke=N` and `SDL_AUDIODRIVER=dummy`. This is software GL (llvmpipe) and counts only as sandbox evidence, not native evidence.
- The hardware independence policy (`docs/HARDWARE_INDEPENDENCE.md`, also summarised in AGENTS.md) applies to all work: no acceptance step may require a display change, and observed hardware facts are recorded, never assumed.
- Communicate with the owner in Polish. Repo docs, code and commits are in English.
