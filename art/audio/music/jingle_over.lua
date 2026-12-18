-- Original for Eagle Defense. D minor. Inverted falling call in the lead and a low iv–i answer.
return {
  format = 1,
  id = "jingle_over",
  rate = 44100,
  channels = 2,
  tempo = 90,
  meter = { 4, 4 },
  rows_per_beat = 4,
  loop = "none",
  gain_q16 = 84080,
  duration_ms = 5000,
  instruments = {
    lead = {
      osc = "pulse",
      pan = 0,
      gain = 4900,
      a = 12,
      d = 300,
      s = 15300,
      r = 160,
      duty = 250,
      lp = 2250,
    },
    bass = { osc = "triangle", pan = 0, gain = 6900, a = 3, d = 200, s = 19500, r = 65, lp = 2700 },
  },
  patterns = {
    over1 = {
      lead = "D-5/12 ... ... A#4/11 ... ... G-4/10 ... ... === E-4/9 ... === ... ... ...",
      bass = "D-2/10 ... ... ... ... ... ... === A-2/10 ... ... ... ... ... ... ===",
    },
    over2 = {
      lead = "A-4/12 ... ... G-4/11 ... ... F-4/10 ... ... === D-4/9 ... === ... ... ...",
      bass = "G-2/10 ... ... ... ... ... ... === D-2/10 ... ... ... ... ... ... ===",
    },
  },
  order = {
    "over1",
    "over2",
  },
}
