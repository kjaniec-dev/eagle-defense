-- Shader contract: crt (G3_PLAN §10.3, §10.4). Data only; GLSL in crt.glsl
-- (Fable 5.2). Optional, OFF by default; runs at screen resolution after
-- the integer upscale, so it never touches screen.canvas (the frame the
-- smoke checks). The smoke and the HiDPI harness force it off.
return {
  name = "crt",
  file = "src/render/shaders/crt.glsl",
  runs_at = "window (physical pixels)",
  draw = "lg.draw(screen.canvas, x, y, 0, scale) to the backbuffer with this shader active",
  output = { canvas = "backbuffer", format = "default" },
  blend = { "alpha", "alphamultiply" },
  inputs = {
    { name = "screen.canvas", kind = "drawn", size = { 640, 360 }, format = "rgba8", dpi = 1 },
  },
  uniforms = {
    u_src_size = { type = "vec2", default = { 640, 360 } },
    u_scale = {
      type = "float",
      default = 3,
      range = { 1, 16 },
      note = "physical px per internal px",
    },
    u_scanline = { type = "float", default = 0.22, range = { 0, 0.6 } },
    u_mask = { type = "float", default = 0.10, range = { 0, 0.4 } },
    u_curvature = { type = "float", default = 0.02, range = { 0, 0.08 } },
    u_vignette = { type = "float", default = 0.18, range = { 0, 0.5 } },
  },
  identity = "all strengths 0 => out == nearest sample of the source (plain upscale)",
  toggle = { cli = "--crt=on|off", key = "3", default = "off" },
  cost = { fetches_per_pixel = 1, note = "one nearest fetch + arithmetic" },
}
