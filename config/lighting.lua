-- Lighting and bloom presentation data (G3 R3; G3_PLAN §10, C2, C5,
-- §18.14). Render-only: src/sim must not require this file.
--
-- Light levels are palette-ramp steps (the composite moves a colour one
-- place along its lighting chain per step, art/src/light_ramps.lua). A light
-- stamp is a pixel-art disc of `radius` canvas pixels whose centre adds
-- `steps` steps, falling off ring by ring (2 x 2 ordered dither between
-- rings). The light canvas has one texel per 2 x 2 canvas pixels.
--
-- Sources (src/render/lights.lua):
--   projectile  steady glow around every projectile (also with flash off)
--   muzzle, impact, cancel, fireball, flash, spawn
--               transient impulses keyed by the effect's drawn frame; the
--               flash mode applies (reduced: at most 1 step and no
--               full-bright frame; off: none)
--   beacon      the showcase HQ emblem's lamp: a slow pulse (steady with
--               flash reduced or off)
--   powerup     G5: the uncollected power-up (above the canopy, never
--               concealed), frame = the icon's pulse frame
--   carrier     G5: a power-up carrier enemy, frame 1 on its red look and
--               2 on its white or crimson look (a transient: none with
--               flash off); concealed like any tank
--   shield      G5: a shielded player tank (steady cool glow); concealed
--               like any tank
-- `emissive` entries are bloom sources (colour 0..1 per channel, radius in
-- emissive texels of 4 x 4 canvas pixels).

return {
  default = "balanced",
  order = { "subtle", "balanced", "cinematic" },

  -- ambient: light-level offset of the whole battlefield (0 = neutral)
  -- step_bias: added to every light's steps (results clamped to 1..4)
  -- radius_num/radius_den: light radius scale (integer maths)
  -- shadow: drop-shadow depth in ramp steps (shade mask)
  -- bloom: intensity and per-channel cap (C5: reduced/off halve the cap)
  presets = {
    subtle = {
      ambient = 0,
      step_bias = -1,
      radius_num = 3,
      radius_den = 4,
      shadow = 1,
      bloom = { intensity = 0.7, cap = 0.16 },
    },
    balanced = {
      ambient = 0,
      step_bias = 0,
      radius_num = 1,
      radius_den = 1,
      shadow = 2,
      bloom = { intensity = 1.0, cap = 0.24 },
    },
    cinematic = {
      ambient = -1,
      step_bias = 1,
      radius_num = 5,
      radius_den = 4,
      shadow = 2,
      bloom = { intensity = 1.15, cap = 0.28 },
    },
  },

  -- Ambient offsets for environments with an installed terrain profile.
  environments = {
    classic = { ambient = 0 },
    countryside = { ambient = 0 },
    industrial = {
      ambient = 0,
      fixture = {
        radius = 36,
        steps = 1,
        core = { 246 / 255, 197 / 255, 62 / 255, 0.42, 1 }, -- gold4
        halo = { 240 / 255, 132 / 255, 36 / 255, 0.20, 2 }, -- orange
      },
    },
    winter = { ambient = 0 },
    stronghold = {
      ambient = -1,
      fixture = {
        radius = 36,
        steps = 1,
        period = 32,
        core = { 240 / 255, 132 / 255, 36 / 255, 0.38, 1 }, -- orange
        halo = { 207 / 255, 58 / 255, 44 / 255, 0.18, 2 }, -- red
      },
    },
  },

  -- bloom level weights (1/4, 1/8) for the bloom_add shader
  bloom_weights = { 0.6, 0.4 },

  sources = {
    projectile = {
      transient = false,
      -- fixed: the preset's step bias never applies, so a shell's own glow
      -- never lifts its background enough to cost readability (C1, checked
      -- on lit frames by the shader check)
      fixed_steps = true,
      light = { radius = 12, steps = 1 },
      emissive = {
        radius = 1,
        player = { 1.0, 0.82, 0.35, 0.55 },
        fast = { 1.0, 0.82, 0.35, 0.55 },
        power = { 1.0, 0.9, 0.55, 0.7 },
        enemy = { 1.0, 0.42, 0.25, 0.55 },
      },
    },
    -- per-frame entries: { radius, steps, emissive radius (0 = none), emissive alpha }
    muzzle = {
      transient = true,
      color = { 1.0, 0.78, 0.36 },
      frames = { { 24, 2, 2, 0.9 }, { 20, 2, 1, 0.6 }, { 14, 1, 0, 0 } },
    },
    impact = {
      transient = true,
      color = { 1.0, 0.72, 0.4 },
      frames = { { 18, 2, 1, 0.7 }, { 16, 2, 1, 0.45 }, { 12, 1, 0, 0 }, { 10, 1, 0, 0 } },
    },
    cancel = {
      transient = true,
      color = { 1.0, 0.85, 0.5 },
      frames = {
        { 22, 2, 2, 0.9 },
        { 20, 2, 1, 0.6 },
        { 16, 1, 1, 0.4 },
        { 14, 1, 0, 0 },
        { 10, 1, 0, 0 },
      },
    },
    -- the 40 px fireball (10 frames): bright core early, cooling to smoke
    fireball = {
      transient = true,
      color = { 1.0, 0.6, 0.25 },
      frames = {
        { 46, 3, 3, 1.0 },
        { 50, 3, 3, 1.0 },
        { 50, 3, 3, 0.9 },
        { 48, 3, 3, 0.75 },
        { 46, 2, 2, 0.6 },
        { 42, 2, 2, 0.45 },
        { 38, 2, 1, 0.3 },
        { 34, 1, 0, 0 },
        { 30, 1, 0, 0 },
        { 24, 1, 0, 0 },
      },
    },
    -- the explosion's full-bright flash (drawn only with flash "full")
    flash = {
      transient = true,
      color = { 1.0, 0.9, 0.7 },
      frames = { { 56, 4, 4, 1.0 }, { 50, 3, 3, 0.8 } },
    },
    spawn = {
      transient = true,
      color = { 0.75, 0.9, 1.0 },
      frames = {
        { 16, 1, 0, 0 },
        { 18, 1, 0, 0 },
        { 20, 1, 1, 0.3 },
        { 20, 1, 1, 0.35 },
        { 22, 2, 1, 0.4 },
        { 22, 2, 1, 0.45 },
        { 24, 2, 2, 0.6 },
        { 18, 1, 1, 0.3 },
      },
    },
    powerup = {
      transient = false,
      color = { 1.0, 0.45, 0.3 },
      frames = { { 20, 1, 1, 0.5 }, { 22, 2, 1, 0.7 } },
    },
    carrier = {
      transient = true,
      color = { 1.0, 0.3, 0.25 },
      frames = { { 16, 1, 1, 0.4 }, { 18, 2, 1, 0.6 } },
    },
    shield = {
      transient = false,
      color = { 0.75, 0.9, 1.0 },
      frames = { { 16, 1, 1, 0.3 } },
    },
    beacon = {
      transient = false,
      color = { 1.0, 0.8, 0.4 },
      period = 64, -- ticks of one pulse
      low = { 22, 1, 1, 0.35 },
      high = { 28, 2, 1, 0.6 },
    },
  },
}
