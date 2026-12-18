return {
  id = "player_eliminated",
  generator = 1,
  seed = 2145,
  length_ms = 1000,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 29279 },
  },
  layers = {
    {
      osc = "triangle",
      ms = 966,
      gain = 25800,
      hz = 147,
      to = 98,
      sweep = 900,
      lfo_hz = 5,
      vibrato = 204,
      a = 8,
      filter = "lp",
      cutoff = 1500,
    },
    { osc = "sine", ms = 375, gain = 4300, hz = 294, to = 140, a = 10 },
  },
}
