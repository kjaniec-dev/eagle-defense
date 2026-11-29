// bloom_blur.glsl -- one direction of the separable bloom blur at 1/4 scale.
//
// Contract: docs/shaders/CONTRACTS.md section 5 "bloom_blur", descriptor bloom_blur.lua
//           (G3_PLAN 10.3, C2).
// Draw:     source (160 x 90) at (0, 0) into a same-size target, blend replace.
//           B1: emissive -> bloom_a with u_dir = (1, 0)
//           B2: bloom_a -> emissive with u_dir = (0, 1)
// Inputs:   tex      the source level, premultiplied
//           u_dir    (1, 0) or (0, 1)
//           u_texel  1 / source size = (1/160, 1/90)
// Output:   rgb = weighted sum of the taps (premultiplied);
//           a   = max(weighted alpha, max(r, g, b)), so rgb <= a always holds.
// Kernel:   9 taps, binomial (1 8 28 56 70 56 28 8 1) / 256, sigma = sqrt(2)
//           texels = 5.7 world pixels per pass. The weights are dyadic, so they
//           sum to exactly 1 at any precision: a flat field stays flat and the
//           blur never gains or loses energy away from the canvas edge.
// Edges:    a tap outside [0, 1] contributes zero (no clamp-to-edge smear),
//           whatever the wrap mode of the source.
// Identity: an all-zero source gives an all-zero target.
// Cost:     9 fetches per pixel at 160 x 90.
// Precision: the sum is accumulated in highp where the fragment stage has it;
//           under mediump it is still exact for zero and for a flat field.

uniform vec2 u_dir;
uniform vec2 u_texel;

#ifdef GL_FRAGMENT_PRECISION_HIGH
#define ED_PRECISE highp
#else
#define ED_PRECISE mediump
#endif

ED_PRECISE vec4 tap(Image src, vec2 uv)
{
  vec2 inside = step(vec2(0.0), uv) * step(uv, vec2(1.0));
  ED_PRECISE vec4 texel = Texel(src, uv);
  return texel * (inside.x * inside.y);
}

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
  vec2 d = u_dir * u_texel;

  ED_PRECISE vec4 sum = tap(tex, texture_coords) * 0.2734375;
  sum += (tap(tex, texture_coords + d) + tap(tex, texture_coords - d)) * 0.21875;
  sum += (tap(tex, texture_coords + d * 2.0) + tap(tex, texture_coords - d * 2.0)) * 0.109375;
  sum += (tap(tex, texture_coords + d * 3.0) + tap(tex, texture_coords - d * 3.0)) * 0.03125;
  sum += (tap(tex, texture_coords + d * 4.0) + tap(tex, texture_coords - d * 4.0)) * 0.00390625;

  sum.a = max(sum.a, max(sum.r, max(sum.g, sum.b)));
  return sum;
}
