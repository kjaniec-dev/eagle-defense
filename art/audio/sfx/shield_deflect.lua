return {
  id = "shield_deflect",
  generator = 1,
  seed = 1420,
  length_ms = 220,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 24779 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 25052 },
  },
  layers = {
    {
      osc = "sine",
      ms = 214,
      gain = 22000,
      hz = 880,
      lfo_hz = 18,
      vibrato = 235,
      a = 5,
      filter = "hp",
      cutoff = 300,
    },
    {
      osc = "sine",
      ms = 202,
      gain = 11200,
      hz = 1320,
      lfo_hz = 18,
      vibrato = 160,
      a = 8,
      filter = "hp",
      cutoff = 300,
    },
  },
}
