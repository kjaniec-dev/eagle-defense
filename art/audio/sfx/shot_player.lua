return {
  id = "shot_player",
  generator = 1,
  seed = 1101,
  length_ms = 140,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 26938 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 26932 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 26686 },
  },
  layers = {
    {
      osc = "pulse",
      ms = 128,
      gain = 28000,
      hz = 300,
      to = 120,
      sweep = 60,
      exp = true,
      a = 1,
      d = 110,
      filter = "lp",
      cutoff = 4000,
    },
    { osc = "noise", ms = 24, gain = 18500, filter = "hp", cutoff = 1800, a = 1 },
  },
}
