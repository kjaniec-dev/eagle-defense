return {
  id = "shot_enemy",
  generator = 1,
  seed = 1159,
  length_ms = 140,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 42272 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 42638 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 42007 },
  },
  layers = {
    {
      osc = "triangle",
      ms = 125,
      gain = 28000,
      hz = 220,
      to = 90,
      sweep = 70,
      exp = true,
      a = 1,
      filter = "lp",
      cutoff = 2500,
    },
    { osc = "noise", ms = 28, gain = 17500, filter = "bp", cutoff = 900, a = 1 },
  },
}
