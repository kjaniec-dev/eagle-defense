return {
  id = "player_respawn",
  generator = 1,
  seed = 1681,
  length_ms = 550,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 22810 },
  },
  layers = {
    { osc = "triangle", ms = 108, gain = 23000, hz = 294, at = 0, a = 4, s = 6500, r = 12 },
    { osc = "triangle", ms = 108, gain = 23000, hz = 370, at = 110, a = 4, s = 6500, r = 12 },
    { osc = "triangle", ms = 108, gain = 23000, hz = 440, at = 220, a = 4, s = 6500, r = 12 },
    { osc = "triangle", ms = 170, gain = 23000, hz = 587, at = 330, a = 4, s = 6500, r = 12 },
    {
      osc = "sine",
      ms = 235,
      gain = 6200,
      hz = 1175,
      at = 313,
      a = 14,
      lfo_hz = 22,
      tremolo = 10000,
    },
  },
}
