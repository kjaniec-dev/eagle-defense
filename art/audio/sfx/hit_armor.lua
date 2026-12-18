return {
  id = "hit_armor",
  generator = 1,
  seed = 1391,
  length_ms = 140,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 28609 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 28844 },
  },
  layers = {
    { osc = "fm", ms = 134, gain = 22000, hz = 650, mod_hz = 1900, fm = 640, fm_to = 85, a = 2 },
    { osc = "noise", ms = 18, gain = 13000, filter = "bp", cutoff = 2000, a = 1 },
  },
}
