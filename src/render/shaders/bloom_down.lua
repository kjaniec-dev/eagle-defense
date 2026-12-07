-- Shader contract: bloom_down (G3_PLAN §10.3, C2). Data only; GLSL in
-- bloom_down.glsl (Fable 5.2). The 1/8 level:
--   B3  emissive (blurred 1/4, 160 x 90) --> bloom_b (80 x 45)
return {
  name = "bloom_down",
  file = "src/render/shaders/bloom_down.glsl",
  runs_at = { 80, 45 },
  draw = "lg.draw(src, 0, 0, 0, 0.5, 0.5) into bloom_b with this shader active",
  output = { canvas = "bloom_b", size = { 80, 45 }, format = "rgba8" },
  blend = { "replace", "premultiplied" },
  inputs = {
    { name = "src", kind = "drawn", size = { 160, 90 }, format = "rgba8", dpi = 1 },
  },
  uniforms = {
    u_texel = { type = "vec2", default = { 1 / 160, 1 / 90 }, note = "1 / source size" },
  },
  -- a wide tent / box downsample (energy-preserving: weights sum to 1)
  identity = "an all-zero source gives an all-zero target",
  toggle = { cli = "--bloom=on|off", key = "2" },
  cost = { fetches_per_pixel = 16, note = "at most 16 taps, 80 x 45" },
}
