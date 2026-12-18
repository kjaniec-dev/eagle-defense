return {
  id = "clock_end",
  generator = 1,
  seed = 1971,
  length_ms = 400,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 18855 },
  },
  layers = {
    { osc = "sine", ms = 285, gain = 24000, hz = 500, to = 1000, sweep = 250, a = 8 },
    { osc = "fm", ms = 37, gain = 9500, hz = 1710, mod_hz = 2100, fm = 280, at = 180, a = 1 },
    { osc = "fm", ms = 37, gain = 9500, hz = 1710, mod_hz = 2100, fm = 280, at = 249, a = 1 },
  },
}
