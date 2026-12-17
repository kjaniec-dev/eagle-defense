return {
  id = "pickup_generic",
  generator = 1,
  seed = 1768,
  length_ms = 400,
  echo = 74,
  feedback = 6500,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 24048 },
  },
  layers = {
    { osc = "pulse", ms = 70, gain = 19000, hz = 990, at = 0, a = 4, s = 6500, r = 12, duty = 13 },
    {
      osc = "pulse",
      ms = 239,
      gain = 19000,
      hz = 1480,
      at = 73,
      a = 4,
      s = 6500,
      r = 12,
      duty = 13,
    },
  },
}
