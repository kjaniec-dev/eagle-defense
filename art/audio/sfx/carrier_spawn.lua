return {
  id = "carrier_spawn",
  generator = 1,
  seed = 1652,
  length_ms = 300,
  echo = 58,
  feedback = 6500,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 21549 },
  },
  layers = {
    { osc = "pulse", ms = 60, gain = 19000, hz = 1050, at = 0, a = 4, s = 6500, r = 12, duty = 25 },
    {
      osc = "pulse",
      ms = 86,
      gain = 19000,
      hz = 1400,
      at = 100,
      a = 4,
      s = 6500,
      r = 12,
      duty = 25,
    },
  },
}
