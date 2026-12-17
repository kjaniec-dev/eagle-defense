-- Offline SFX evidence. Playback policy is the runtime's; equal-power
-- panning here is a preview and does not model OpenAL or the native device.
local audio = require("src.audio")
local backend = require("src.audio.backend_null")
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

local root = assert(arg[1], "supply listening bundle directory")
local report = {
  "# G7-D SFX measurements",
  "",
  "Offline PCM at 44.1 kHz. True peak is a 4× intersample estimate.",
  "",
  "| File | LUFS-M | LUFS-I | Sample dBFS | Est. dBTP | SHA-256 |",
  "|---|---:|---:|---:|---:|---|",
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
  if not path:match("^sfx/[^/]+_PLACEHOLDER%.wav$") then
    checksums[#checksums + 1] = sha256.hex(bytes) .. "  " .. path
  end
end

local function save_wav(path, samples, channels, target_ceiling)
  local measures = loud.measure(samples, channels)
  assert(
    measures.peak <= (target_ceiling or -1),
    ("%s peak %.2f dBFS exceeds ceiling"):format(path, measures.peak)
  )
  local bytes = wav.encode(samples, channels)
  save(path, bytes)
  local digest = sha256.hex(bytes)
  if path:match("^sfx/[^/]+_PLACEHOLDER%.wav$") then
    checksums[#checksums + 1] = digest .. "  " .. path
  end
  report[#report + 1] = ("| `%s` | %.2f | %.2f | %.2f | %.2f | `%s` |"):format(
    path,
    measures.momentary,
    measures.integrated,
    measures.peak,
    measures.true_peak,
    digest
  )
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

local per_tick = wav.rate / 60
local function mix_backend()
  local device, voices = backend.new(), {}
  local function pan(gain, position)
    local angle = (position + 1) * math.pi / 4
    return gain * math.cos(angle), gain * math.sin(angle)
  end
  device.play = function(r, gain, loop)
    local l, rr = pan(gain, r.pan)
    local handle =
      { pcm = pcm[r.cue][r.variant], index = 1, loop = loop, l = l, r = rr, to_l = l, to_r = rr }
    voices[#voices + 1] = handle
    return handle
  end
  device.voice = function(h, gain, position)
    h.to_l, h.to_r = pan(gain, position)
  end
  device.stop = function(h)
    for i, current in ipairs(voices) do
      if current == h then
        table.remove(voices, i)
        return
      end
    end
  end
  local function render_tick(out)
    for frame = 1, per_tick do
      local l, r = 0, 0
      for _, voice in ipairs(voices) do
        local x = voice.pcm[voice.index]
        if x then
          local t = frame / per_tick
          l = l + x * (voice.l + (voice.to_l - voice.l) * t)
          r = r + x * (voice.r + (voice.to_r - voice.r) * t)
          voice.index = voice.index + 1
          if voice.loop and voice.index > #voice.pcm then
            voice.index = 1
          end
        end
      end
      if out then
        out[#out + 1] = math.floor(l + 0.5)
        out[#out + 1] = math.floor(r + 0.5)
      end
    end
    for _, voice in ipairs(voices) do
      voice.l, voice.r = voice.to_l, voice.to_r
    end
  end
  return device, render_tick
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
  local device, render_tick = mix_backend()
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
  local frames = window * per_tick * 2
  for i = #out + 1, frames do
    out[i] = 0
  end
  -- Apply a 10 ms clip-edge fade to edits cut inside a live sound.
  local edge = wav.rate / 100 * 2
  for i = 1, edge do
    local gain = math.floor((i - 1) / 2) / (edge / 2)
    out[i] = math.floor(out[i] * gain)
    out[#out - i + 1] = math.floor(out[#out - i + 1] * gain)
  end
  save_wav(path, out, 2)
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

save(
  "README.md",
  table.concat({
    "# G7-D SFX listening bundle",
    "",
    "Original SFX candidates rendered offline. Music enters the consolidated bundle in G7-E.",
    "",
    "- `sfx/` contains every original mono WAV and the tour in inventory order.",
    "- `weapons_and_impacts.wav` and `pickups_and_critical.wav` compare the first variants.",
    "- `treads_and_ice.wav` runs the tick-driven movement ramp, stereo traverse, skid and stop.",
    "- `sfx_repeat/` cycles variants 20 times. Enemy shot/bound repeat at the 3/4-tick cooldown. "
      .. "Player shot/brick break use representative 8/9-tick spacing. Repeats play at 0.55 gain.",
    scenes[1],
    scenes[2],
    "",
    "The scenes use the shipped cue mapping and voice policy with offline equal-power stereo. "
      .. "OpenAL playback, native panning and audible acceptance remain pending.",
    "",
    "See `event_to_cue.md`, `loudness.md` and `SHA256SUMS`.",
    "",
  }, "\n")
)
save("loudness.md", table.concat(report, "\n") .. "\n")
table.sort(checksums)
local checksum_file = assert(frozen.open_write(root .. "/SHA256SUMS"))
assert(checksum_file:write(table.concat(checksums, "\n") .. "\n"))
assert(checksum_file:close())
print(("listening-bundle: %d files checked and hashed in %s"):format(#checksums, root))
