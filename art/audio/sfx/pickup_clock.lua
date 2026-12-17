return {
  id = "pickup_clock",
  generator = 1,
  seed = 1855,
  length_ms = 600,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 19866 },
  },
  layers = {
    { osc = "fm", ms = 48, gain = 21000, hz = 2000, mod_hz = 2850, fm = 210, at = 0, a = 1 },
    { osc = "fm", ms = 48, gain = 21000, hz = 1600, mod_hz = 2850, fm = 210, at = 120, a = 1 },
    { osc = "fm", ms = 48, gain = 21000, hz = 2000, mod_hz = 2850, fm = 210, at = 240, a = 1 },
    { osc = "fm", ms = 48, gain = 21000, hz = 1600, mod_hz = 2850, fm = 210, at = 360, a = 1 },
    { osc = "sine", ms = 549, gain = 16000, hz = 1000, to = 500, a = 8, s = 4800 },
  },
}
