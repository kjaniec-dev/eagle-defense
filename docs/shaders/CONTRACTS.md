# G3 R3 shader contracts

Status: written by the lead (Opus) **before any GLSL**, as G3_PLAN §10.2 requires. The binding sources are G3_PLAN §10, §18.2 (C2), §18.3 (C3), §18.5 (C5) and §18.14. Each pass has a data-only descriptor in `src/render/shaders/<name>.lua` (inputs, output, blend, uniforms with defaults and ranges, identity case, toggle, cost) next to its GLSL in `src/render/shaders/<name>.glsl`. `tests/render/shader_contract_spec.lua` checks the descriptors against the GLSL source; the real-app shader check (`make shader-check`) compiles, validates and runs them.

**Model provenance.** The GLSL files are implemented by **Fable 5.2** (`claude-fable-5-2`), dispatched as a dedicated shader task with this document as its brief. Opus writes the contracts, the Lua side (`src/render/post.lua`, `src/render/lights.lua`) and the tests, and independently reviews every shader before it is committed. The provenance of each file is recorded in `docs/art/g3-r3/README.md`.

## 1. Language subset (every shader)

- LÖVE 11.5 pixel shaders with the `vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)` entry point; `Texel()` for sampling; `uniform`/`extern` declarations.
- Source compatible with **GLSL 1.20** and **GLSL ES 1.00** (LÖVE prepends its own header): no integer bit operations, no `texelFetch`, no dynamic indexing of arrays with non-constant indices, loops only with constant bounds (`break` allowed), no `#version` line and no `#pragma language glsl3`.
- Precision: the shaders must give the specified result under GLES `mediump` (LÖVE's default fragment precision on GLES); `highp` is used only behind `#ifdef GL_FRAGMENT_PRECISION_HIGH`. Index search uses the **nearest palette colour** (argmin), never an equality threshold, so it is exact under reduced precision.
- No gamma conversion (`t.gammacorrect` is false): 8-bit values are data.
- Every shader must pass `love.graphics.validateShader(false, src)` **and** `love.graphics.validateShader(true, src)`, and compile with `love.graphics.newShader` under desktop GL (Mesa llvmpipe 4.5 core) and under a real GLES 3.2 context (`LOVE_GRAPHICS_USE_OPENGLES=1`).

## 2. Canvases (C2; all `dpiscale = 1`, `nearest`, no mipmaps, clamp)

| Canvas | Size | Written by | Contents |
|---|---|---|---|
| `world` | 640 × 360 | sprites (`alpha`, texel-exact) | the unlit scene; every pixel an exact palette colour, alpha 1 |
| `shade` | 640 × 360 | shadow masks (`lighten`) | R = `k/255`, `k` ∈ {0, 1, 2} ramp steps darker; zero on every forest cell |
| `light` | 320 × 180 | ambient fill (`replace`), light stamps (`add`) | R = light level, neutral 128; one texel = 2 × 2 world pixels |
| `emissive` | 160 × 90 | emissive stamps (`add`); reused by blur B2 | the only bloom source; one texel = 4 × 4 world pixels |
| `bloom_a` | 160 × 90 | blur B1 | ping-pong |
| `bloom_b` | 80 × 45 | `bloom_down` B3 | the ⅛ level |
| `screen.canvas` | 640 × 360 | composite or blit (`replace`), bloom B4 (`add`), HUD (`alpha`) | the final internal frame (smoke-checked) |

## 3. Palette LUT (`assets/sprites/light_lut.png`, 48 × 8)

- Built by `love tools/build_sprites` from `art/palette.gpl` and the lighting chains in `art/src/light_ramps.lua`; `make art-check` verifies the decoded RGBA of the committed file.
- Column `i − 1` belongs to palette index `i` (1…48). Row 3 (0-based) is **neutral**: exactly the palette colour (the composite uses this row for the index search). Row `3 + s` is the colour `s` steps along the colour's lighting chain (rows 0–2 darker, 4–7 brighter), clamped at the chain ends. Every LUT texel is a master-palette colour, so the lit frame stays palette-pure.

## 4. Pass graph per frame (post on; `src/render/post.lua`)

```text
world        sprites, canopy, particles                       (always; with lights off the
                                                               void checkerboard shadows go here)
emissive     clear 0 → emissive stamps of visible sources      (bloom on)
B1 blur H    emissive → bloom_a                                (bloom on)
B2 blur V    bloom_a → emissive                                (bloom on)
B3 down      emissive → bloom_b                                (bloom on)
shade        tank shadow masks (lighten), forest cells zeroed  (lights on)
light        clear 128 → field rect = 128 + 32·ambient → stamps (add, scissor field;
             partial sources under a forest stencil)           (lights on)
composite    world → screen.canvas (replace)                   (lights on)   | blit (lights off)
B4 add       emissive ×4 → screen.canvas (add, scissor field)  (bloom on)
HUD          screen.canvas (alpha)                             (always)
present      integer upscale; CRT shader at window resolution  (crt on; off by default)
```

The bloom chain runs before the composite so that the composite and the bloom add share one canvas switch: a frame with a terrain-cache update uses at most 11 canvas switches (budget 12, C7).

`post.executed` lists the passes that ran in the frame in execution order (`bloom_blur`, `bloom_blur`, `bloom_down`, then `composite` or `blit`, then `bloom_add`; `crt` is reported by the screen). A shader-on run fails if a requested pass is missing from it (C5).

## 5. Per-shader contracts

### composite (`composite.glsl`)
- Draw: `world` drawn at (0, 0) into `screen.canvas`, blend `replace`.
- Uniforms: `u_lut` (48 × 8), `u_light` (320 × 180), `u_shade` (640 × 360).
- Maths, per pixel at texture coordinate `uv` of `world`:
  - `index = argmin_i |world.rgb − LUT(i, 3).rgb|²` over the 48 columns (constant loop);
  - `light_offset = floor((Texel(u_light, uv).r · 255 + 0.5) / 32) − 4`;
  - `shade_steps = floor(Texel(u_shade, uv).r · 255 + 0.5)`;
  - `level = clamp(3 + light_offset − shade_steps, 0, 7)`;
  - `out = vec4(LUT(index, level).rgb, 1)`, with `LUT(i, r)` sampled at `((i + 0.5)/48, (r + 0.5)/8)`.
- Identity: light 128 and shade 0 everywhere ⇒ `out == world` byte for byte.

### bloom_blur (`bloom_blur.glsl`)
- Draw: source at (0, 0) into a same-size target (160 × 90), blend `replace`.
- Uniforms: `u_dir` ∈ {(1, 0), (0, 1)}, `u_texel = (1/160, 1/90)`.
- A fixed-weight 1D kernel along `u_dir` with at most 9 taps, weights summing to 1; texels outside [0, 1] contribute 0 (no edge smear). Output alpha = max of the weighted alpha (or 1 where any colour is present); colour premultiplied.

### bloom_down (`bloom_down.glsl`)
- Draw: the 160 × 90 source scaled 0.5 into the 80 × 45 `bloom_b`, blend `replace`.
- Uniform: `u_texel = (1/160, 1/90)`. An energy-preserving tent/box downsample of at most 16 taps that also widens the blur.

### bloom_add (`bloom_add.glsl`)
- Draw: the blurred ¼ level (`emissive` after B2) scaled ×4 into `screen.canvas`, blend `add` (premultiplied), scissor = the battlefield rectangle (164, 24, 312, 312).
- Uniforms: `u_eighth` (80 × 45), `u_qtexel`, `u_etexel`, `u_weights` (default 0.6, 0.4), `u_intensity` (0…2), `u_cap` (0…0.5).
- `out.rgb = min(u_intensity · (w.x · up(quarter) + w.y · up(eighth)), vec3(u_cap))`, `out.a = 0`. `up()` is a manual bilinear reconstruction (the canvases are nearest-filtered), so the glow is smooth and never blocky.
- Identity: `u_intensity = 0` or `u_cap = 0` ⇒ `screen.canvas` unchanged.

### crt (`crt.glsl`)
- Draw: `screen.canvas` at the integer viewport (x, y, scale) onto the backbuffer.
- Uniforms: `u_src_size` (640, 360), `u_scale` (physical px per internal px), `u_scanline`, `u_mask`, `u_curvature`, `u_vignette` (ranges in `crt.lua`).
- Scanlines aligned to internal rows, a light aperture mask, mild barrel curvature (pixels outside the curved screen are black), vignette. Identity: every strength 0 ⇒ the plain nearest upscale.

## 6. Lua-side rules (Opus; not in GLSL)

- **Lights** (`src/render/lights.lua`, pure): each frame derives light and emissive instances from the presentation state — projectiles, muzzle flashes, impacts, cancels, explosion fireballs, the respawn shimmer and the showcase HQ beacon — as integer stamps (radius, peak steps) at light- and emissive-canvas texels. Stamps are pixel-art discs (concentric levels, 2 × 2 ordered-dither edges) generated once per run.
- **Concealment (C3, T2).** A source is classified at its own box every frame: `hidden` ⇒ no light, no emissive; `partial` ⇒ light under the forest stencil (no canopy texel receives it) and no emissive; `visible` ⇒ both. A particle emitted by a hidden source never emits. Shadows never darken a forest cell.
- **Flash modes (C5, T1).** `full`: every light and emissive impulse. `reduced`: transient impulses (muzzle, impact, cancel, explosion, respawn) are clamped to one step and drop their full-bright frames; the bloom cap is halved. `off`: no transient light or emissive impulse at all, the bloom cap is halved; steady sources (projectile glow, the HQ beacon without its pulse) stay. The mode applies to effects already running.
- **HUD isolation.** Light outside the battlefield is neutral and bloom is scissored to it, so every pixel outside the battlefield frame is identical with post on and off (tested), and the HUD is drawn after post-FX.
- **Presets.** `subtle`, `balanced` (proposed default) and `cinematic` set the ambient offset, the light step scale and radius, and the bloom intensity and cap (`config/presentation.lua`).
- **Fallbacks (C5).** Every shader is compiled under `pcall`; a failure logs the GLSL error, disables that pass and leaves the shader-off path (blit, no bloom) complete. `--fault=bad-shader:<name>` substitutes an invalid source for one pass (induced fallback tests only); any fallback in a normal shader-on run is a failure.

## 7. Implementation notes (R3, recorded after the Fable 5.2 implementation and the Opus review)

- **LUT row 7 is unreachable** under the approved C2 formula: the largest light byte is 255, so the largest offset is `floor(255.5 / 32) − 4 = +3` and the highest level is 6. The LUT keeps 8 rows as approved; changing the formula would need owner approval.
- **The bloom cap is applied on the 8-bit grid** (`floor(u_cap · 255) / 255`), so the added value never exceeds `u_cap` byte for byte (a plain `min` would round 0.25 up to 64/255).
- **Outline colours never brighten** (`art/src/light_ramps.lua`, chain `outline`, `no_brighten`): `void` and `ink` keep their value under any light and may only deepen in shade, so every gameplay silhouette keeps its dark 1 px outline (ART_DIRECTION §2.1). This was found necessary by the shader-on C1 check (the cinematic projectile light lifted the shell outline to 5.70 : 1).
- **Projectile glow** keeps one light step in every preset (`fixed_steps`), and the cinematic bloom is 1.15 / 0.28, so every preset meets C1 on lit frames.
- **Precision.** Mesa's GLES path really lowers `mediump` to 16-bit floats in the sandbox. The composite is exact there; blur and add are within 0.56/255 of desktop GL. The CRT scanline and mask phases need `highp` (present on every desktop GL and on Apple GPUs); without fragment `highp` they drift at scale 4.

