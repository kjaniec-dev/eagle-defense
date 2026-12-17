return {
  id = "shovel_end",
  generator = 1,
  seed = 2058,
  length_ms = 350,
  variants = {
    { pitch = 65536, seed = 0, norm_gain_q16 = 19991 },
  },
  layers = {
    {
      osc = "fm",
      ms = 310,
      gain = 22000,
      hz = 420,
      mod_hz = 1130,
      fm = 490,
      fm_to = 77,
      to = 190,
      sweep = 270,
      a = 5,
    },
    {
      osc = "noise",
      ms = 133,
      gain = 14200,
      filter = "bp",
      cutoff = 950,
      at = 51,
      a = 2,
      cutoff_to = 470,
    },
  },
}
