return {
  id = "pickup_star",
  generator = 1,
  seed = 1797,
  length_ms = 500,
  echo = 58,
  feedback = 6800,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 21353 },
  },
  layers = {
    {
      osc = "pulse",
      ms = 410,
      gain = 19000,
      hz = 330,
      to = 990,
      sweep = 300,
      a = 8,
      filter = "lp",
      cutoff = 3800,
    },
    { osc = "triangle", ms = 390, gain = 7600, hz = 660, to = 1980, sweep = 300, a = 8 },
  },
}
