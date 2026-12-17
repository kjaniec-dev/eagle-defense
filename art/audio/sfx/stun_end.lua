return {
  id = "stun_end",
  generator = 1,
  seed = 2116,
  length_ms = 250,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 19291 },
  },
  layers = {
    { osc = "pulse", ms = 89, gain = 22000, hz = 440, duty = 25, to = 880, sweep = 80, a = 3 },
    { osc = "pulse", ms = 120, gain = 16200, hz = 1320, duty = 25, at = 89, a = 4 },
  },
}
