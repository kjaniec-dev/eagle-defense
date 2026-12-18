return {
  id = "hit_bound",
  generator = 1,
  seed = 1246,
  length_ms = 80,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 63081 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 64019 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 63492 },
  },
  layers = {
    { osc = "noise", ms = 68, gain = 24500, filter = "lp", cutoff = 700, a = 1 },
    { osc = "sine", ms = 47, gain = 19000, hz = 90, a = 1, to = 73 },
  },
}
