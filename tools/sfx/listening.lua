-- Offline SFX and music evidence. Playback policy is the runtime's; equal-power
-- panning here is a preview and does not model OpenAL or the native device.
local audio = require("src.audio")
local pcm_backend = require("tools.music.pcm_backend")
local config = require("config.audio")
local cues = require("src.audio.cues")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local levels = require("tools.lib.levels")
local serialize = require("src.core.serialize")
local fs = require("tools.lib.fs")
local frozen = require("tools.lib.frozen")
local sha256 = require("tools.lib.sha256")
local wav = require("tools.audio_lib.wav")
local loud = require("tools.audio_lib.loudness")
local measure = require("tools.music.measure")

local root = assert(arg[1], "supply listening bundle directory")
local decoded = assert(arg[2], "supply LÖVE-decoded PCM directory")
local report = {
  "# G7-D and G7-E listening measurements",
  "",
  "44.1 kHz. OGG measurements use LÖVE-decoded PCM. True peak is a 4× intersample estimate.",
  "",
  "| File | Seconds | LUFS-M | LUFS-I | Sample dBFS | Est. dBTP | SHA-256 |",
  "|---|---:|---:|---:|---:|---:|---|",
}
local mapping = {
  "# Event-to-cue mapping",
  "",
  "| Event and condition | Cue | Priority | Group | Gain (dB) | Cooldown (ticks) | Variants |",
  "|---|---|---:|---|---:|---:|---:|",
}
local checksums = {}
local pcm = {}

local function save(path, bytes)
  local out = assert(frozen.open_write(root .. "/" .. path))
  assert(out:write(bytes))
  assert(out:close())
  checksums[#checksums + 1] = sha256.hex(bytes) .. "  " .. path
end

local function report_row(path, bytes, samples, channels, measures)
  report[#report + 1] = ("| `%s` | %.3f | %.2f | %.2f | %.2f | %.2f | `%s` |"):format(
    path,
    #samples / (channels * wav.rate),
    measures.momentary,
    measures.integrated,
    measures.peak,
    measures.true_peak,
    sha256.hex(bytes)
  )
end

local function save_wav(path, samples, channels)
  local measures = loud.measure(samples, channels)
  assert(measures.peak <= -1, ("%s peak %.2f dBFS exceeds ceiling"):format(path, measures.peak))
  local bytes = wav.encode(samples, channels)
  save(path, bytes)
  report_row(path, bytes, samples, channels, measures)
end

local function silence(out, ms)
  for _ = 1, math.floor(wav.rate * ms / 1000) do
    out[#out + 1] = 0
  end
end

local function append(out, samples)
  for _, value in ipairs(samples) do
    out[#out + 1] = value
  end
end

for _, id in ipairs(config.order) do
  local d = config.cues[id]
  pcm[id] = {}
  for variant = 1, d.variants do
    local asset = config.asset(id, variant)
    local filename = "sfx/" .. asset:match("([^/]+)$")
    local samples = wav.decode(assert(fs.read(asset)), 1)
    pcm[id][variant] = samples
    save_wav(filename, samples, 1)
  end
  mapping[#mapping + 1] = ("| %s | `%s` | %d | %s | %d | %s | %d |"):format(
    d.trigger:gsub("|", "\\|"),
    id,
    d.priority,
    d.group,
    d.gain_db,
    d.cooldown or "—",
    d.variants
  )
end
mapping[#mapping + 1] = ""
mapping[#mapping + 1] = "Unmapped events stay silent. Stage clear and game over signal music. "
  .. "The tread and skid are derived from the player's sampled movement and slide state."
save("event_to_cue.md", table.concat(mapping, "\n") .. "\n")

local function compare(name, order)
  local out = {}
  for _, id in ipairs(order) do
    append(out, pcm[id][1])
    silence(out, 300)
  end
  save_wav(name, out, 1)
end

compare("sfx/sfx_tour.wav", config.order)
compare("weapons_and_impacts.wav", {
  "shot_player",
  "shot_player_fast",
  "shot_enemy",
  "shot_enemy_power",
  "bullet_cancel",
  "hit_bound",
  "hit_brick",
  "brick_break",
  "hit_steel",
  "steel_break",
  "hit_armor",
  "shield_deflect",
})
compare("pickups_and_critical.wav", {
  "powerup_spawned",
  "pickup_generic",
  "pickup_star",
  "player_upgraded",
  "pickup_helmet",
  "pickup_clock",
  "pickup_shovel",
  "shovel_warning",
  "player_stunned",
  "stun_end",
  "explode_small",
  "explode_heavy",
  "grenade_blast",
  "player_destroyed",
  "hq_hit",
  "hq_destroyed",
  "player_eliminated",
  "extra_life",
})

local per_tick = pcm_backend.per_tick
local function read_music(track)
  local bytes = assert(fs.read(decoded .. "/" .. track.id .. ".wav"))
  assert(wav.validate(bytes, 2) == track.samples)
  return bytes
end

local function mix_backend()
  return pcm_backend.new(pcm, function(track)
    return read_music(track):sub(45)
  end)
end

local seams = {
  "",
  "Decoded loop seams (maximum channel step and nearby P99, PCM units).",
  "",
  "| Theme | Wrap step | Nearby P99 |",
  "|---|---:|---:|",
}
for _, track in ipairs(config.music.order) do
  local is_theme = track.bar_frames ~= nil
  local folder = is_theme and "music" or "cues"
  local path = folder .. "/" .. track.path:match("([^/]+)$")
  local encoded = assert(fs.read(track.path))
  local samples = wav.decode(read_music(track), 2)
  local m = measure.track(track.id, samples, is_theme)
  save(path, encoded)
  report_row(path, encoded, samples, 2, m)
  if is_theme then
    seams[#seams + 1] = ("| %s | %d | %d |"):format(track.id, m.step, m.p99)
    local cut, excerpt = 6 * 44100 * 2, {}
    -- 12 seconds per crossing; a short edit fade between the two excerpts.
    for pass = 1, 2 do
      for i = 1, cut * 2 do
        local sample = i <= cut and samples[#samples - cut + i] or samples[i - cut]
        local edge = math.min(1, (i - 1) / 1764, (cut * 2 - i) / 1764)
        excerpt[(pass - 1) * cut * 2 + i] = math.floor(sample * edge)
      end
    end
    save_wav("music/" .. track.id .. "_seam.wav", excerpt, 2)
  end
  collectgarbage()
end
local mix_stats = {
  "",
  "Raw runtime-policy mixes before clip-edge fades.",
  "",
  "| Scene | Sample peak dBFS | Theme seconds | Lowest theme gain |",
  "|---|---:|---:|---:|",
}
local function mix_row(path, stats)
  mix_stats[#mix_stats + 1] = ("| %s | %.2f | %.3f | %.4f |"):format(
    path,
    20 * math.log10(stats.peak / 32768),
    stats.music_frames / 44100,
    stats.min_theme_gain
  )
end

local function replay_window(name, path)
  local fixture =
    assert(serialize.decode(assert(fs.read("tests/fixtures/replays/" .. name .. ".lua"))))
  local active = tuning.load()
  local opts = { resolve_stage = levels.read_stage, resolve_arena = levels.read_arena }
  local counts, state = { [0] = 0 }, cues.new()
  opts.on_tick = function(world, tick, events)
    counts[tick] = counts[tick - 1] + #cues.map(state, events, world)
  end
  assert(replay.run(fixture, active, opts))
  local window, best, from = 1800, -1, 1
  for i = 1, math.max(1, #counts - window + 1) do
    local count = counts[math.min(#counts, i + window - 1)] - counts[i - 1]
    if count > best then
      best, from = count, i
    end
  end
  local device, render_tick, stats = mix_backend()
  local a = audio.new({
    backend_factory = function()
      return device
    end,
  })
  local out = {}
  a.signal("stage_start", { env = "classic", fresh = true, players = fixture.players })
  opts.on_tick = function(world, tick, events)
    if tick < from + window then
      a.events(events, world)
      render_tick(tick >= from and out or nil)
    end
  end
  assert(replay.run(fixture, active, opts))
  assert(#out == math.min(window, #counts - from + 1) * per_tick * 2)
  if path == "mix_scene.wav" then
    assert(#out == window * per_tick * 2, "primary combat window must be 30 seconds")
    assert(
      stats.min_theme_gain <= config.music_gain * 0.36,
      "combat window missed critical ducking"
    )
  end
  -- Apply a 10 ms clip-edge fade to edits cut inside a live sound.
  local edge = wav.rate / 100 * 2
  for i = 1, edge do
    local gain = math.floor((i - 1) / 2) / (edge / 2)
    out[i] = math.floor(out[i] * gain)
    out[#out - i + 1] = math.floor(out[#out - i + 1] * gain)
  end
  save_wav(path, out, 2)
  assert(stats.music_frames > 0, "combat clip must contain production music")
  mix_row(path, stats)
  a.quit()
  return ("- `%s` uses `%s`, ticks %d–%d, %d mapped SFX requests."):format(
    path,
    name,
    from,
    math.min(#counts, from + window - 1),
    best
  )
end

local scenes = {
  replay_window("stage02_g6_stun_hostile", "mix_scene.wav"),
  replay_window("stage01_g6_friendly_fire", "mix_classic.wav"),
}

do
  local device, render_tick = mix_backend()
  local a = audio.new({
    backend_factory = function()
      return device
    end,
  })
  local w = {
    tick = 0,
    tuning = { fast_bullet_level = 1 },
    tanks = { { id = 1, present = true, x = 420, y = 1600 } },
  }
  local out = {}
  a.signal("stage_start", { fresh = true, players = 1, world = w })
  for tick = 1, 230 do
    w.tick = tick
    if tick > 30 and tick <= 143 then
      w.tanks[1].x = w.tanks[1].x + 17
    end
    if tick == 120 then
      w.tanks[1].slide_dir = "right"
    elseif tick == 144 then
      w.tanks[1].slide_dir = nil
    end
    a.events({}, w)
    render_tick(out)
  end
  save_wav("treads_and_ice.wav", out, 2)
  a.quit()
end

for _, row in ipairs({
  { "shot_player", 8 },
  { "shot_enemy", 3 },
  { "hit_bound", 4 },
  { "brick_break", 9 },
}) do
  local id, spacing = row[1], row[2]
  local device, render_tick = mix_backend()
  local out = {}
  for tick = 1, 19 * spacing + 32 do
    if (tick - 1) % spacing == 0 and tick <= 19 * spacing + 1 then
      local variant = 1 + math.floor((tick - 1) / spacing) % #pcm[id]
      device.play({ cue = id, variant = variant, pan = 0 }, 0.55, false)
    end
    render_tick(out)
  end
  save_wav("sfx_repeat/" .. id .. ".wav", out, 2)
end

local function sequence(path, env, run)
  local device, render_tick, stats = mix_backend()
  local a = audio.new({
    backend_factory = function()
      return device
    end,
  })
  local out, world = {}, { tick = 0, tuning = { fast_bullet_level = 1 }, tanks = {} }
  local function start(name, fresh)
    a.signal("stage_start", { env = name, fresh = fresh, players = 0 })
    render_tick(out)
  end
  local function step(n, events)
    for i = 1, n do
      world.tick = world.tick + 1
      a.events(i == 1 and events or {}, world)
      render_tick(out)
    end
  end
  start(env, true)
  run(a, start, step, stats)
  save_wav(path, out, 2)
  mix_row(path, stats)
  a.quit()
end

for _, env in ipairs({ "classic", "countryside", "industrial", "winter", "stronghold" }) do
  sequence("sequences/start_" .. env .. ".wav", env, function(_, _, step)
    step(209 + 20 * 60)
  end)
end
sequence("sequences/clear.wav", "classic", function(a, _, step)
  step(420)
  step(1, { { type = "stage_clear" } })
  a.signal("tally")
  step(260)
end)
sequence("sequences/defeat.wav", "industrial", function(a, _, step, stats)
  step(420)
  step(1, { { type = "hq_destroyed" } })
  step(10)
  assert(stats.min_theme_gain <= 0.56 * 0.36, "critical HQ cue did not duck the preview")
  step(1, { { type = "game_over" } })
  a.signal("over")
  step(340)
end)
sequence("sequences/chapter_10_to_11.wav", "classic", function(a, start, step)
  step(480)
  step(1, { { type = "stage_clear" } })
  a.signal("tally")
  a.prepare("countryside")
  step(265)
  start("countryside", false)
  step(209 + 20 * 60)
end)
sequence("sequences/same_chapter_resume.wav", "winter", function(a, start, step)
  step(600)
  step(1, { { type = "stage_clear" } })
  a.signal("tally")
  a.prepare("winter")
  step(265)
  start("winter", false)
  step(209 + 20 * 60)
end)

save(
  "README.md",
  table.concat({
    "# Eagle Defense G7-D and G7-E listening checklist",
    "",
    "These are original candidate assets. Allow about 30–40 minutes. "
      .. "Record your output device and setup.",
    "",
    "1. Play the SFX tour and comparisons. "
      .. "Check shot ownership, impacts, pickups, explosions and warnings.",
    "2. Play the four repeat tests. "
      .. "Mark harsh, tiring or overly dominant cues and listen to treads and skid.",
    "3. Play the five complete themes. "
      .. "Note chapter identity, development, fatigue, and any resemblance to existing music.",
    "4. Play each seam excerpt. "
      .. "Each contains two end-to-start crossings, six seconds into each half.",
    "5. Compare the five stingers, two jingles and fanfare. "
      .. "Check the chapter transition and same-chapter resume.",
    "6. Play the combat scenes and defeat sequence. "
      .. "Check masking, stereo placement and critical cues.",
    "",
    scenes[1],
    scenes[2],
    "",
    "The scenes use shipped music decoded by LÖVE "
      .. "and the runtime cue, voice, transition and ducking policies.",
    "The offline preview uses equal-power stereo. "
      .. "Native playback and artistic acceptance remain pending.",
    "",
    "See the event map, loudness report and SHA256SUMS alongside this checklist.",
    "",
  }, "\n")
)
for _, line in ipairs(seams) do
  report[#report + 1] = line
end
for _, line in ipairs(mix_stats) do
  report[#report + 1] = line
end
save("loudness.md", table.concat(report, "\n") .. "\n")
table.sort(checksums)
local checksum_file = assert(frozen.open_write(root .. "/SHA256SUMS"))
assert(checksum_file:write(table.concat(checksums, "\n") .. "\n"))
assert(checksum_file:close())
print(("listening-bundle: %d files checked and hashed in %s"):format(#checksums, root))
