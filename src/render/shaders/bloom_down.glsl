// bloom_down.glsl -- the 1/8 bloom level: a tent downsample of the blurred 1/4 level.
//
// Contract: docs/shaders/CONTRACTS.md section 5 "bloom_down", descriptor bloom_down.lua
//           (G3_PLAN 10.3, C2).
// Draw:     the 160 x 90 source scaled 0.5 into bloom_b (80 x 45), blend replace.
// Inputs:   tex      the blurred 1/4 level, premultiplied
//           u_texel  1 / source size = (1/160, 1/90)
// Output:   rgb = weighted sum of the taps (premultiplied);
//           a   = max(weighted alpha, max(r, g, b)).
// Kernel:   16 taps, the 4 x 4 source texels around the target pixel centre,
//           separable tent (1 3 3 1) / 8 on each axis. A target pixel centre
//           lies on a source texel corner, so the taps sit at -1.5, -0.5, +0.5
//           and +1.5 source texels: every tap is a texel centre and nearest
//           filtering is unambiguous.
//           Energy: each source texel gives exactly 1/2 per axis to the target
//           (3/8 + 1/8), so the sum over the target is 1/4 of the sum over the
//           source, which is exact for a 2:1 downsample. The tent adds 0.75
//           source texel^2 of variance per axis, widening the glow.
// Edges:    a tap outside [0, 1] contributes zero.
// Identity: an all-zero source gives an all-zero target.
// Cost:     16 fetches per pixel at 80 x 45.
// Precision: the sum is accumulated in highp where the fragment stage has it;
//           under mediump it is still exact for zero and for a flat field.

uniform vec2 u_texel;

#ifdef GL_FRAGMENT_PRECISION_HIGH
#define ED_PRECISE highp
#else
#define ED_PRECISE mediump
#endif

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
  ED_PRECISE vec4 sum = vec4(0.0);

  for (int j = 0; j < 4; j++) {
    float oy = float(j) - 1.5;
    float wy = 1.0 + 2.0 * step(abs(oy), 1.0);
    for (int i = 0; i < 4; i++) {
      float ox = float(i) - 1.5;
      float wx = 1.0 + 2.0 * step(abs(ox), 1.0);
      vec2 uv = texture_coords + vec2(ox, oy) * u_texel;
      vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
      ED_PRECISE vec4 texel = Texel(tex, uv);
      sum += texel * (wx * wy * inside.x * inside.y);
    }
  }

  sum *= 0.015625;
  sum.a = max(sum.a, max(sum.r, max(sum.g, sum.b)));
  return sum;
}
