return {
  id = "powerup_removed",
  generator = 1,
  seed = 1739,
  length_ms = 250,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 27810 },
  },
  layers = {
    { osc = "noise", ms = 227, gain = 19300, filter = "bp", cutoff = 2000, a = 4, cutoff_to = 600 },
  },
}
