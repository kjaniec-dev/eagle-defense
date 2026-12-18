return {
  id = "hit_brick",
  generator = 1,
  seed = 1304,
  length_ms = 120,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 63800 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 75221 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 74673 },
  },
  layers = {
    { osc = "noise", ms = 89, gain = 23000, filter = "bp", cutoff = 1100, a = 1, resonance = 2 },
    { osc = "triangle", ms = 34, gain = 14200, hz = 160, a = 1, to = 120 },
  },
}
