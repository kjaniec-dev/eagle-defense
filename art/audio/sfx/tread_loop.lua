return {
  id = "tread_loop",
  generator = 1,
  seed = 2203,
  length_ms = 500,
  loop = true,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 6600 },
  },
  layers = {
    {
      osc = "pulse",
      ms = 500,
      gain = 16500,
      hz = 56,
      loop_cycles = 28,
      filter = "lp",
      cutoff = 300,
    },
    {
      osc = "noise",
      ms = 500,
      gain = 14800,
      filter = "lp",
      cutoff = 400,
      lfo_cycles = 8,
      tremolo = 20700,
    },
  },
}
