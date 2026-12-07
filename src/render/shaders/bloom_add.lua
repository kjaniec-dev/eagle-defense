-- Shader contract: bloom_add (G3_PLAN §10.3, C2, C5). Data only; GLSL in
-- bloom_add.glsl (Fable 5.2). Adds the capped bloom to screen.canvas after
-- the composite (or after the plain blit when lights are off):
--   B4  draw the 1/4 level (emissive, blurred) scaled x4 into screen.canvas,
--       blend add, scissor = the battlefield rectangle, so the HUD panels
--       never receive bloom.
return {
  name = "bloom_add",
  file = "src/render/shaders/bloom_add.glsl",
  runs_at = { 640, 360 },
  draw = "lg.draw(emissive, 0, 0, 0, 4, 4) into screen.canvas; scissor = field",
  output = { canvas = "screen.canvas", size = { 640, 360 }, format = "rgba8" },
  blend = { "add", "premultiplied" },
  inputs = {
    { name = "quarter", kind = "drawn", size = { 160, 90 }, format = "rgba8", dpi = 1 },
    { name = "u_eighth", kind = "Canvas", size = { 80, 45 }, format = "rgba8", dpi = 1 },
  },
  uniforms = {
    u_eighth = { type = "Image" },
    u_qtexel = { type = "vec2", default = { 1 / 160, 1 / 90 } },
    u_etexel = { type = "vec2", default = { 1 / 80, 1 / 45 } },
    -- weight of each level, then the overall intensity, then the cap
    u_weights = { type = "vec2", default = { 0.6, 0.4 }, range = { 0, 1 } },
    u_intensity = { type = "float", default = 1.0, range = { 0, 2 } },
    -- maximum added value per channel (C5: reduced/off flash halve it)
    u_cap = { type = "float", default = 0.25, range = { 0, 0.5 } },
  },
  -- out.rgb = min(u_intensity * (w.x * up(quarter) + w.y * up(eighth)), u_cap)
  -- out.a   = 0 (blend add, premultiplied: the alpha of screen.canvas stays 1)
  -- up() = manual bilinear reconstruction (the canvases are nearest-filtered)
  identity = "u_intensity = 0, u_cap = 0 or all-zero levels => screen.canvas unchanged",
  toggle = { cli = "--bloom=on|off", key = "2" },
  cost = { fetches_per_pixel = 8, note = "4 + 4 taps for the manual bilinear upsample" },
}
