// bloom_add.glsl -- adds the capped two-level bloom to screen.canvas.
//
// Contract: docs/shaders/CONTRACTS.md section 5 "bloom_add", descriptor bloom_add.lua
//           (G3_PLAN 10.3, C2, C5).
// Draw:     the blurred 1/4 level (160 x 90) scaled x4 into screen.canvas,
//           blend add (premultiplied), scissor = the battlefield rectangle.
// Inputs:   tex          the 1/4 level (160 x 90), nearest-filtered
//           u_eighth     the 1/8 level (80 x 45), nearest-filtered
//           u_qtexel     1 / quarter size = (1/160, 1/90)
//           u_etexel     1 / eighth size  = (1/80, 1/45)
//           u_weights    weight of the 1/4 and of the 1/8 level
//           u_intensity  overall gain, 0..2
//           u_cap        maximum added value per channel, 0..0.5
// Output:   rgb = min(u_intensity * (w.x * up(quarter) + w.y * up(eighth)), cap)
//           a   = 0, so the alpha of screen.canvas stays 1 under blend add.
//           up() is a manual bilinear reconstruction from four nearest taps,
//           with edge texels replicated (coordinates clamped to texel centres,
//           so the result does not depend on the wrap mode).
// Cap:      the limit is applied on the 8-bit grid: cap = floor(u_cap * 255) / 255.
//           The target is rgba8 and rounds to nearest, so a plain min(x, u_cap)
//           would add round(u_cap * 255) / 255, which is above u_cap whenever
//           the fraction is >= 0.5 (u_cap = 0.25 would add 64/255 = 0.251).
//           With the floor the added value never exceeds u_cap, byte for byte.
//           (A mediump uniform holds u_cap to 11 bits; a cap whose product
//           u_cap * 255 lies within 0.03 below an integer can then land one
//           byte higher. The caps 0.5, 0.25 and 0.125 are exact.)
// Identity: u_intensity = 0, u_cap = 0 or all-zero levels give rgba = 0, and
//           screen.canvas is unchanged.
// Cost:     8 fetches per pixel (4 + 4) at 640 x 360 inside the scissor.

uniform Image u_eighth;
uniform vec2 u_qtexel;
uniform vec2 u_etexel;
uniform vec2 u_weights;
uniform float u_intensity;
uniform float u_cap;

#ifdef GL_FRAGMENT_PRECISION_HIGH
#define ED_PRECISE highp
#else
#define ED_PRECISE mediump
#endif

ED_PRECISE vec3 upsample(Image level, vec2 uv, vec2 texel)
{
  // The level size as exact integers, whatever the precision of 1 / size.
  ED_PRECISE vec2 size = floor(1.0 / texel + 0.5);
  ED_PRECISE vec2 p = uv * size - 0.5;
  ED_PRECISE vec2 base = floor(p);
  ED_PRECISE vec2 f = p - base;

  vec2 lo = vec2(0.5) / size;
  vec2 hi = vec2(1.0) - lo;
  vec2 a = clamp((base + 0.5) / size, lo, hi);
  vec2 b = clamp((base + 1.5) / size, lo, hi);

  ED_PRECISE vec3 c00 = Texel(level, a).rgb;
  ED_PRECISE vec3 c10 = Texel(level, vec2(b.x, a.y)).rgb;
  ED_PRECISE vec3 c01 = Texel(level, vec2(a.x, b.y)).rgb;
  ED_PRECISE vec3 c11 = Texel(level, b).rgb;

  return mix(mix(c00, c10, f.x), mix(c01, c11, f.x), f.y);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
  ED_PRECISE vec3 quarter = upsample(tex, texture_coords, u_qtexel);
  ED_PRECISE vec3 eighth = upsample(u_eighth, texture_coords, u_etexel);

  ED_PRECISE vec3 glow = u_intensity * (u_weights.x * quarter + u_weights.y * eighth);
  ED_PRECISE float cap = floor(u_cap * 255.0) / 255.0;

  return vec4(max(min(glow, vec3(cap)), vec3(0.0)), 0.0);
}
