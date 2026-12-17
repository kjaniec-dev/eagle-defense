return {
  id = "shield_end",
  generator = 1,
  seed = 2000,
  length_ms = 300,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 15391 },
  },
  layers = {
    { osc = "sine", ms = 262, gain = 23000, hz = 330, to = 165, sweep = 250, a = 10 },
    { osc = "sine", ms = 100, gain = 4900, hz = 660, to = 350, a = 8 },
  },
}
