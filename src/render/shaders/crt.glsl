// crt.glsl -- optional CRT presentation pass (off by default).
//
// Contract: docs/shaders/CONTRACTS.md section 5 "crt", descriptor crt.lua
//           (G3_PLAN 10.3, 10.4).
// Draw:     screen.canvas (640 x 360, nearest) at the integer viewport
//           (x, y, scale) onto the backbuffer, at physical resolution.
// Inputs:   tex          screen.canvas
//           u_src_size   internal size (640, 360)
//           u_scale      physical pixels per internal pixel (integer)
//           u_scanline   scanline depth, 0..0.6
//           u_mask       aperture-mask depth, 0..0.4
//           u_curvature  barrel curvature, 0..0.08
//           u_vignette   corner darkening, 0..0.5
// Output:   the nearest sample of the source, darkened by the four effects and
//           multiplied by the draw colour, as the default shader does.
//   curvature  source = c * (1 + k r^2) / (1 + k) around the centre, r^2 in
//              normalised screen units. The edge midpoints stay fixed, the
//              corners pull in, nothing is cropped; outside the curved screen
//              the output is black, with a one-physical-pixel soft edge.
//   scanlines  one cosine beam per internal row, 1 at the beam centre and
//              1 - u_scanline in the gap. The beam centre sits on a physical
//              pixel centre for odd and for even scales, so scale 2 gives
//              bright/dark rows and scale 1 gives no darkening. A pure cosine
//              has a constant mean over the 2+ physical rows of an internal
//              row, which keeps the moire from curvature negligible.
//   mask       vertical R, G, B stripes, one physical pixel each, fixed to the
//              viewport (it does not bend with the image): each column keeps
//              one channel and scales the other two by 1 - u_mask.
//   vignette   1 - u_vignette * (r^2 / 2)^2: 0 at the centre, full at the corners.
// Identity: every strength 0 gives exactly the plain nearest upscale. The
//           curvature is an offset that is exactly zero at k = 0, so the sample
//           coordinate is the texture coordinate, and every factor is exactly 1.
// Cost:     1 fetch per pixel plus arithmetic (one cos).
// Precision: the coordinate maths is highp where the fragment stage has it.
//           A 16-bit mediump float cannot hold a pixel centre beyond 1024, so
//           without highp the scanline and mask phases degrade and the
//           identity is exact only up to scale 3.

uniform vec2 u_src_size;
uniform float u_scale;
uniform float u_scanline;
uniform float u_mask;
uniform float u_curvature;
uniform float u_vignette;

#ifdef GL_FRAGMENT_PRECISION_HIGH
#define ED_PRECISE highp
#else
#define ED_PRECISE mediump
#endif

vec4 effect(vec4 color, Image tex, vec2 texture_coords, vec2 screen_coords)
{
  ED_PRECISE vec2 uv = texture_coords;
  ED_PRECISE vec2 c = uv * 2.0 - 1.0;
  ED_PRECISE float r2 = dot(c, c);
  ED_PRECISE float scale = max(u_scale, 1.0);

  // Barrel curvature as an offset from uv. The offset is exactly zero when
  // u_curvature is 0, so the sample coordinate is then uv itself.
  ED_PRECISE vec2 src = uv + c * (0.5 * u_curvature * (r2 - 1.0) / (1.0 + u_curvature));

  // Coverage of the curved screen: distance to its edge in physical pixels.
  ED_PRECISE vec2 edge_px = min(src, 1.0 - src) * u_src_size * scale;
  float inside = clamp(min(edge_px.x, edge_px.y) + 1.0, 0.0, 1.0);

  // Keep the fetch on a texel centre whatever the wrap mode.
  ED_PRECISE vec2 half_texel = vec2(0.5) / u_src_size;
  vec4 texel = Texel(tex, clamp(src, half_texel, 1.0 - half_texel));

  // Scanlines aligned to the internal rows.
  ED_PRECISE float row = src.y * u_src_size.y;
  ED_PRECISE float beam = (floor((scale - 1.0) * 0.5) + 0.5) / scale;
  ED_PRECISE float gap = 0.5 - 0.5 * cos(6.28318530718 * (fract(row) - beam));
  ED_PRECISE float shade = 1.0 - u_scanline * gap;

  // Aperture mask: R, G, B stripes one physical pixel wide, counted from the
  // left edge of the viewport. The column comes from the undistorted uv (the
  // mask stays fixed to the glass); screen_coords is a mediump parameter and
  // cannot hold a pixel centre beyond x = 1024.
  ED_PRECISE float column = floor(uv.x * u_src_size.x * scale);
  ED_PRECISE float phase = fract((column + 0.5) / 3.0);
  float red = step(phase, 0.3333);
  float blue = step(0.6667, phase);
  vec3 keep = vec3(red, 1.0 - red - blue, blue);
  ED_PRECISE vec3 mask = vec3(1.0) - u_mask * (vec3(1.0) - keep);

  // Vignette.
  ED_PRECISE float v = r2 * 0.5;
  shade *= 1.0 - u_vignette * v * v;

  ED_PRECISE vec3 rgb = texel.rgb;
  return vec4(rgb * mask * (shade * inside), texel.a) * color;
}
