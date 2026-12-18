local config = require("config.music")
local fs = require("tools.lib.fs")
local frozen = require("tools.lib.frozen")
local measure = require("tools.music.measure")
local render = require("tools.music.render")
local serialize = require("src.core.serialize")
local sha256 = require("tools.lib.sha256")
local tracker = require("tools.music.tracker")
local wav = require("tools.audio_lib.wav")

local full = arg[1] == "--full"
assert(not arg[1] or full, "usage: check.lua [--full [output_dir]]")
local manifest = assert(serialize.decode(assert(fs.read("assets/manifest.lua")))).files
assert(#config.order == 13)
assert(#fs.list_files("art/audio/music", "%.lua$") == #config.order)
assert(#fs.list_files("assets/audio/music", "%.ogg$") == #config.order)
local ids = {}
for _, descriptor in ipairs(config.order) do
  local id = descriptor.id
  assert(not ids[id], "duplicate soundtrack entry")
  ids[id] = true
  local track = tracker.load(id)
  local entry = assert(manifest[descriptor.path], "missing manifest entry for " .. id)
  local encoded = assert(fs.read(descriptor.path))
  assert(encoded:sub(1, 4) == "OggS" and #encoded == entry.size)
  assert(sha256.hex(encoded) == entry.sha256, "OGG SHA-256 mismatch: " .. id)
  assert(
    entry.params == "art/audio/music/" .. id .. ".lua" and entry.candidate and entry.placeholder
  )
  assert(track.samples == descriptor.samples and math.ceil(track.samples / 735) == descriptor.ticks)
  if track.data.loop == "whole" then
    assert(#track.bars == #descriptor.bar_frames and descriptor.stream)
    for i, frame in ipairs(track.bars) do
      assert(frame == descriptor.bar_frames[i], "bar frame mismatch: " .. id)
    end
  else
    assert(not descriptor.bar_frames and descriptor.stream == (id == "fanfare_complete"))
  end
  local excerpt = wav.encode(render.samples(track, true), 2):sub(45)
  assert(sha256.hex(excerpt) == descriptor.excerpt_sha256, "excerpt SHA-256 mismatch: " .. id)
  if full then
    local samples = render.samples(track)
    local bytes = wav.encode(samples, 2)
    assert(bytes:sub(45, 44 + #excerpt) == excerpt, "excerpt differs from full PCM: " .. id)
    local digest = sha256.hex(bytes:sub(45))
    assert(digest == entry.pcm_sha256, "full PCM SHA-256 mismatch: " .. id)
    local m = measure.track(id, samples, track.data.loop == "whole")
    print(
      ("%s: %d frames, %.2f LUFS-I, %.2f dBFS, %.2f dBTP, seam %s/%s; %s"):format(
        id,
        track.samples,
        m.integrated,
        m.peak,
        m.true_peak,
        m.step or "—",
        m.p99 or "—",
        digest
      )
    )
    if arg[2] then
      local output = assert(frozen.open_write(arg[2] .. "/" .. id .. ".wav"))
      assert(output:write(bytes))
      assert(output:close())
    end
  end
  collectgarbage()
end
print(
  ("music-check: %d tracks; %s and committed OGG SHA-256 verified"):format(
    #config.order,
    full and "full PCM and excerpts" or "short PCM excerpts"
  )
)
