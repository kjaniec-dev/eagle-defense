return {
  id = "explode_small",
  generator = 1,
  seed = 1449,
  length_ms = 500,
  drive = 365,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 49590 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 49464 },
    { pitch = 68240, seed = 14, norm_gain_q16 = 48999 },
  },
  layers = {
    {
      osc = "noise",
      ms = 489,
      gain = 24500,
      filter = "lp",
      cutoff = 3000,
      at = 0,
      a = 2,
      cutoff_to = 400,
      r = 40,
    },
    { osc = "sine", ms = 209, gain = 12250, hz = 80, at = 0, to = 40, a = 4, sweep = 209, r = 38 },
  },
}
