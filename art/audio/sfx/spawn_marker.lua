return {
  id = "spawn_marker",
  generator = 1,
  seed = 1623,
  length_ms = 600,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 14022 },
    { pitch = 63304, seed = 7, norm_gain_q16 = 14069 },
  },
  layers = {
    {
      osc = "sine",
      ms = 575,
      gain = 24000,
      hz = 400,
      to = 1200,
      sweep = 500,
      a = 100,
      lfo_hz = 12,
      tremolo = 22938,
    },
    { osc = "noise", ms = 515, gain = 3100, filter = "hp", cutoff = 6000, a = 100 },
  },
}
