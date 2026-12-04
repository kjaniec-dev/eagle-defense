// composite.glsl -- palette-ramp lighting, the only place light is applied.
//
// Contract: docs/shaders/CONTRACTS.md section 5 "composite", descriptor composite.lua
//           (G3_PLAN 10.3, C2).
// Draw:     world (640 x 360) at (0, 0) into screen.canvas, blend replace.
// Inputs:   tex      world canvas; every pixel an exact palette colour, alpha 1
//           u_lut    48 x 8 palette LUT; column = palette index - 1, row 3 = neutral
//           u_light  320 x 180, R = light level, neutral 128/255, one step = 32/255
//           u_shade  640 x 360, R = k/255 ramp steps darker
// Output:   vec4(LUT(index, level).rgb, 1)
//             index        = argmin_i |world.rgb - LUT(i, 3).rgb|^2, first minimum wins
//             light_offset = floor((R_light * 255 + 0.5) / 32) - 4
//             shade_steps  = floor(R_shade * 255 + 0.5)
//             level        = clamp(3 + light_offset - shade_steps, 0, 7)
// Identity: R_light = 128/255 and R_shade = 0 give level 3, the palette colour
//           itself, so the output equals the world canvas byte for byte.
// Cost:     51 fetches per pixel (48 LUT + light + shade + result), no branches
//           that change the fetch count.
//
// Precision (GLES mediump, 10-bit mantissa, range 2^14):
//   * The index search is an argmin, never an equality test. The difference is
//     scaled by 16 before squaring so that the smallest non-zero distance
//     (one 8-bit step) cannot underflow and the largest (3 * 16^2 = 768)
//     cannot overflow. Scaling does not change the argmin.
//   * LUT coordinates are texel centres ((i + 0.5)/48, (r + 0.5)/8), far from
//     any texel edge at any precision.
//   * The level arithmetic uses highp where the fragment stage has it.
// No gamma conversion: 8-bit values are data.

uniform Image u_lut;
uniform Image u_light;
uniform Image u_shade;

#ifdef GL_FRAGMENT_PRECISION_HIGH
#define ED_PRECISE highp
#else
#define ED_PRECISE mediump
#endif

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
  vec3 world = Texel(tex, texture_coords).rgb;

  // Nearest palette colour over the 48 columns of the neutral row (row 3).
  float best_u = 0.5 / 48.0;
  float best_d = 4096.0;
  for (int i = 0; i < 48; i++) {
    float u = (float(i) + 0.5) / 48.0;
    vec3 d = (Texel(u_lut, vec2(u, 3.5 / 8.0)).rgb - world) * 16.0;
    float dist = dot(d, d);
    if (dist < best_d) {
      best_d = dist;
      best_u = u;
    }
  }

  // Nearest light texel (one covers 2 x 2 world pixels) and the shade mask.
  ED_PRECISE float light = Texel(u_light, texture_coords).r;
  ED_PRECISE float shade = Texel(u_shade, texture_coords).r;
  ED_PRECISE float light_offset = floor((light * 255.0 + 0.5) / 32.0) - 4.0;
  ED_PRECISE float shade_steps = floor(shade * 255.0 + 0.5);
  float level = clamp(3.0 + light_offset - shade_steps, 0.0, 7.0);

  return vec4(Texel(u_lut, vec2(best_u, (level + 0.5) / 8.0)).rgb, 1.0);
}
