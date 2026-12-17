return {
  id = "ice_skid",
  generator = 1,
  seed = 2174,
  length_ms = 300,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 11492 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 11377 },
  },
  layers = {
    {
      osc = "noise",
      ms = 281,
      gain = 26000,
      filter = "bp",
      cutoff = 3000,
      cutoff_to = 1500,
      resonance = 4,
      a = 6,
    },
    { osc = "noise", ms = 131, gain = 3500, filter = "lp", cutoff = 1150, at = 10, a = 4 },
  },
}
