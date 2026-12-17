return {
  id = "hq_hit",
  generator = 1,
  seed = 1565,
  length_ms = 200,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 26934 },
  },
  layers = {
    { osc = "fm", ms = 196, gain = 22000, hz = 500, mod_hz = 1250, fm = 460, fm_to = 95, a = 1 },
    { osc = "sine", ms = 135, gain = 9500, hz = 103, to = 73, a = 2 },
  },
}
