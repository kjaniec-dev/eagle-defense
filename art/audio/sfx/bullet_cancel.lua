return {
  id = "bullet_cancel",
  generator = 1,
  seed = 1217,
  length_ms = 100,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 24148 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 24329 },
  },
  layers = {
    { osc = "fm", ms = 97, gain = 22000, hz = 1800, mod_hz = 2700, fm = 384, fm_to = 115, a = 1 },
  },
}
