-- Shader contract: bloom_blur (G3_PLAN §10.3, C2). Data only; GLSL in
-- bloom_blur.glsl (Fable 5.2). A separable blur run twice at 1/4 scale:
--   B1  emissive (160 x 90) --dir (1, 0)--> bloom_a (160 x 90)
--   B2  bloom_a  (160 x 90) --dir (0, 1)--> emissive (160 x 90, reused)
return {
  name = "bloom_blur",
  file = "src/render/shaders/bloom_blur.glsl",
  runs_at = { 160, 90 },
  draw = "lg.draw(src, 0, 0) into the target canvas, same size, with this shader active",
  output = { canvas = "bloom_a | emissive", size = { 160, 90 }, format = "rgba8" },
  blend = { "replace", "premultiplied" },
  inputs = {
    { name = "src", kind = "drawn", size = { 160, 90 }, format = "rgba8", dpi = 1 },
  },
  uniforms = {
    u_dir = { type = "vec2", default = { 1, 0 }, allowed = { { 1, 0 }, { 0, 1 } } },
    u_texel = { type = "vec2", default = { 1 / 160, 1 / 90 }, note = "1 / source size" },
  },
  -- fixed-weight kernel, constant tap count, weights sum to 1; texels
  -- outside the canvas count as black (no clamp-to-edge smear)
  identity = "an all-zero source gives an all-zero target",
  toggle = { cli = "--bloom=on|off", key = "2" },
  cost = { fetches_per_pixel = 9, note = "at most 9 taps per pass, 160 x 90" },
}
