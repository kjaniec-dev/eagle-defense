-- Shader contract: composite (G3_PLAN §10.2, §10.3, clarification C2).
-- Data only. The GLSL lives in composite.glsl (Fable 5.2); src/render/post.lua
-- loads both and tests/render/shader_contract_spec.lua checks this table.
return {
  name = "composite",
  file = "src/render/shaders/composite.glsl",
  -- The only place light is applied (C2): world -> screen.canvas, once.
  runs_at = { 640, 360 },
  draw = "lg.draw(world, 0, 0) into screen.canvas with this shader active",
  output = { canvas = "screen.canvas", size = { 640, 360 }, format = "rgba8" },
  blend = { "replace", "premultiplied" },
  inputs = {
    -- the drawn texture (LÖVE's `tex` argument of effect())
    { name = "world", kind = "drawn", size = { 640, 360 }, format = "rgba8", dpi = 1 },
    { name = "u_lut", kind = "Image", size = { 48, 8 }, format = "rgba8", dpi = 1 },
    { name = "u_light", kind = "Canvas", size = { 320, 180 }, format = "rgba8", dpi = 1 },
    { name = "u_shade", kind = "Canvas", size = { 640, 360 }, format = "rgba8", dpi = 1 },
  },
  uniforms = {
    u_lut = { type = "Image" },
    u_light = { type = "Image" },
    u_shade = { type = "Image" },
  },
  constants = {
    PALETTE_SIZE = 48, -- LUT columns = palette indices 1..48 (column i-1)
    LEVELS = 8, -- LUT rows; row 3 (0-based) is neutral = the palette itself
    NEUTRAL_ROW = 3,
    LIGHT_STEP = 32, -- one light step = 32/255 in the light canvas R channel
    LIGHT_NEUTRAL = 128, -- R value of a neutral light texel (offset 0)
  },
  -- level = clamp(3 + light_offset - shade_steps, 0, 7)
  --   light_offset = floor((R_light * 255 + 0.5) / 32) - 4, nearest light texel
  --   (each light texel covers 2 x 2 world pixels)
  --   shade_steps  = floor(R_shade * 255 + 0.5)  (0, 1 or 2)
  -- index = argmin over i of |world.rgb - LUT[i, NEUTRAL_ROW].rgb|^2
  -- out   = vec4(LUT[index, level].rgb, 1.0)
  identity = "R_light = 128/255 everywhere and R_shade = 0 => out == world, byte for byte",
  toggle = {
    cli = "--lights=on|off",
    key = "1",
    off = "world reaches screen.canvas by the plain blit",
  },
  cost = {
    fetches_per_pixel = 51,
    note = "48 LUT fetches (index search) + light + shade + result",
  },
}
