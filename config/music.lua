-- Production tracker inventory. Bar starts are integer sample positions.
local M = { themes = {}, stingers = {}, order = {} }

local function track(id, samples, excerpt_sha256, tempo, beats, bars)
  local result = {
    id = id,
    path = "assets/audio/music/" .. id .. "_PLACEHOLDER.ogg",
    samples = samples,
    ticks = math.ceil(samples / 735),
    excerpt_sha256 = excerpt_sha256,
    stream = tempo ~= nil or id == "fanfare_complete",
  }
  if tempo then
    result.bar_frames = {}
    for i = 0, bars - 1 do
      result.bar_frames[i + 1] = math.floor(i * beats * 60 * 44100 / tempo)
    end
  end
  M.order[#M.order + 1] = result
  return result
end

M.complete = track(
  "fanfare_complete",
  1058400,
  "b7ff98b36be7f6293d125d2a6a3e79cbb75de1ff6ebbf841b8a3a0bb15ed863d"
)
M.tally =
  track("jingle_clear", 176400, "2429666f3b005aca56b24a4ca05c7a833165e859d6193ffffea9f5f741218bbd")
M.over =
  track("jingle_over", 220500, "0f4ea2a50ed730e64a4729f35e9c22eb010dc4adc0ebf1f3e1e9ebbc48028e7a")
M.stingers.classic = track(
  "stinger_start_classic",
  154350,
  "33c84d20ceecfa4c478213934eaf3db05e96b5899254b6cef90ab9568be2d70c"
)
M.stingers.countryside = track(
  "stinger_start_countryside",
  154350,
  "75dbe24cf488626316b3f2f2e4e0660519cae4c6501422de04fe0c89146fbad5"
)
M.stingers.industrial = track(
  "stinger_start_industrial",
  154350,
  "b8c6eb5badf3326eab04651cbc59b8543c75633d356361604fa4c99119f32e1f"
)
M.stingers.stronghold = track(
  "stinger_start_stronghold",
  154350,
  "be81c9f7c4a2e917c6e686d27194e57693cf64ec1736245b1edf48a7ab2e7880"
)
M.stingers.winter = track(
  "stinger_start_winter",
  154350,
  "691e4e8f4c35e5e2d8a61733c6338055550320560d5590731a11cbb12c90e7aa"
)
M.themes.classic = track(
  "theme_classic",
  4169454,
  "3682c80d462f7c31e476df95443e33caf60f24e41b07f022b85797b83023e6a1",
  132,
  4,
  52
)
M.themes.countryside = track(
  "theme_countryside",
  4032000,
  "9b34f57ed0abaa93595f2e1349afcd8729ab664d2aa7c430668ef21fb53fc91e",
  252,
  6,
  64
)
M.themes.industrial = track(
  "theme_industrial",
  4233600,
  "08e21b0b25cedcd744e48fc0739e1a4e06a4a476c8252c03d065724e5eaaaca7",
  140,
  4,
  56
)
M.themes.stronghold = track(
  "theme_stronghold",
  4456421,
  "004e7e0917de7db109a2d947781e20f942e884393c14ac1c006ea98953f489ea",
  152,
  4,
  64
)
M.themes.winter = track(
  "theme_winter",
  3969000,
  "fd59bb3bce1da98989f82b2ab6a30a1ef50a8f13aaf7a53620c6f891433d2ae7",
  96,
  3,
  48
)

return M
