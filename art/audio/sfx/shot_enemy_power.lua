return {
  id = "shot_enemy_power",
  generator = 1,
  seed = 1188,
  length_ms = 140,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 47680 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 47850 },
  },
  layers = {
    { osc = "triangle", ms = 125, gain = 26000, hz = 260, to = 100, sweep = 66, exp = true, a = 1 },
    { osc = "noise", ms = 21, gain = 19600, filter = "hp", cutoff = 2500, a = 1 },
  },
}
