return {
  id = "hit_steel",
  generator = 1,
  seed = 1275,
  length_ms = 180,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 21417 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 21563 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 21297 },
  },
  layers = {
    { osc = "fm", ms = 174, gain = 22000, hz = 1200, mod_hz = 3370, fm = 512, fm_to = 77, a = 1 },
    { osc = "noise", ms = 12, gain = 12400, filter = "hp", cutoff = 4000, a = 1 },
  },
}
