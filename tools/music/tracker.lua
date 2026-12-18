local fs = require("tools.lib.fs")
local serialize = require("src.core.serialize")
local M = { rate = 44100 }
local semitones = {
  ["C-"] = 0,
  ["C#"] = 1,
  ["D-"] = 2,
  ["D#"] = 3,
  ["E-"] = 4,
  ["F-"] = 5,
  ["F#"] = 6,
  ["G-"] = 7,
  ["G#"] = 8,
  ["A-"] = 9,
  ["A#"] = 10,
  ["B-"] = 11,
}
local waves = {
  pulse = true,
  triangle = true,
  saw = true,
  sweep = true,
  noise = true,
  fm = true,
  pad = true,
}

local function fields(value, allowed, label)
  assert(type(value) == "table", label .. " is not a table")
  for key in pairs(value) do
    assert(
      type(key) == "string" and allowed:find(" " .. key .. " ", 1, true),
      label .. ": unknown field " .. tostring(key)
    )
  end
end

local function integer(value, low, high, label)
  assert(
    type(value) == "number" and value >= low and value <= high and value == math.floor(value),
    label .. " out of range"
  )
  return value
end

local function sequence(value, low, high, label)
  assert(type(value) == "table", label .. " is not an array")
  local count = integer(#value, low, high, label .. " length")
  for k in pairs(value) do
    integer(k, 1, count, label .. " index")
  end
  for i = 1, count do
    assert(value[i] ~= nil, label .. " is sparse")
  end
  return count
end

local function identifier(value)
  return type(value) == "string" and #value <= 48 and value:match("^[%a][%w_]*$")
end

local function instrument(inst)
  fields(inst, " osc pan gain a d s r duty lp hp bits ratio depth from to send ", "instrument")
  assert(waves[inst.osc], "unknown oscillator")
  integer(inst.pan, -100, 100, "pan")
  integer(inst.gain, 1, 32768, "instrument gain")
  integer(inst.a, 1, 500, "attack")
  integer(inst.d, 0, 2500, "decay")
  integer(inst.s, 0, 32768, "sustain")
  integer(inst.r, 1, 1500, "release")
  if inst.lp ~= nil then
    integer(inst.lp, 100, 12000, "low pass")
  end
  if inst.hp ~= nil then
    integer(inst.hp, 100, 12000, "high pass")
  end
  if inst.send ~= nil then
    integer(inst.send, 1, 32768, "echo send")
  end
  if inst.duty ~= nil or inst.osc == "pulse" then
    assert(inst.osc == "pulse", "duty requires pulse")
    integer(inst.duty, 1, 999, "pulse duty")
  end
  if inst.bits ~= nil then
    assert(inst.osc == "saw", "bit crush requires saw")
    integer(inst.bits, 4, 15, "bit depth")
  end
  if inst.ratio ~= nil or inst.depth ~= nil or inst.osc == "fm" then
    assert(inst.osc == "fm", "FM parameters require FM")
    integer(inst.ratio, 1, 12, "FM ratio")
    integer(inst.depth, 1, 16, "FM depth")
  end
  if inst.from ~= nil or inst.to ~= nil or inst.osc == "sweep" then
    assert(inst.osc == "sweep", "pitch sweep parameters require sweep")
    integer(inst.from, 40, 1000, "sweep start")
    integer(inst.to, 20, inst.from, "sweep end")
  end
end

local function token(cell)
  if cell == "..." then
    return false
  end
  if cell == "===" then
    return { off = true }
  end
  local pitch, octave, volume = cell:match("^([A-G][#%-])([1-7])/(%d%d?)$")
  if not pitch then
    pitch, octave = cell:match("^([A-G][#%-])([1-7])$")
    volume = 12
  end
  assert(semitones[pitch] and octave, "invalid row token: " .. cell)
  return {
    note = 12 * (tonumber(octave) - 1) + semitones[pitch],
    volume = integer(tonumber(volume), 0, 15, "volume"),
  }
end

function M.positions(rows, tempo, rows_per_beat)
  local denominator = tempo * rows_per_beat
  local whole = math.floor(M.rate * 60 / denominator)
  local remainder = M.rate * 60 % denominator
  local offsets, sample, carry = { [0] = 0 }, 0, 0
  for i = 1, rows do
    carry = carry + remainder
    sample = sample + whole + math.floor(carry / denominator)
    carry = carry % denominator
    offsets[i] = sample
  end
  return offsets
end

function M.parse(bytes)
  local data = assert(serialize.decode(bytes))
  fields(
    data,
    " format id rate channels tempo rows_per_beat meter loop gain_q16 duration_ms "
      .. "instruments echo patterns order ",
    "track"
  )
  assert(data.format == 1 and data.rate == M.rate and data.channels == 2, "unsupported format")
  assert(identifier(data.id), "invalid track id")
  integer(data.tempo, 40, 260, "BPM")
  integer(data.rows_per_beat, 2, 12, "rows per beat")
  sequence(data.meter, 2, 2, "meter")
  local beats = integer(data.meter[1], 2, 6, "beats per bar")
  assert(data.meter[2] == 4 or data.meter[2] == 8, "invalid meter denominator")
  assert(data.loop == "whole" or data.loop == "none", "invalid loop mode")
  integer(data.gain_q16, 1, 524288, "master gain")
  assert((data.duration_ms ~= nil) == (data.loop == "none"), "one-shots require duration")
  if data.duration_ms then
    integer(data.duration_ms, 100, 30000, "duration")
  end
  local rows_per_bar = beats * data.rows_per_beat
  local voices = {}
  assert(type(data.instruments) == "table", "missing instruments")
  for name, inst in pairs(data.instruments) do
    assert(identifier(name), "invalid instrument name")
    instrument(inst)
    voices[#voices + 1] = name
  end
  integer(#voices, 1, 12, "instrument count")
  table.sort(voices)
  if data.echo ~= nil then
    fields(data.echo, " ms feedback mix ", "echo")
    integer(data.echo.ms, 10, 800, "echo delay")
    integer(data.echo.feedback, 0, 16384, "echo feedback")
    integer(data.echo.mix, 1, 16384, "echo mix")
  end
  assert(type(data.patterns) == "table", "missing patterns")
  local parsed, sizes = {}, {}
  for name, pattern in pairs(data.patterns) do
    assert(identifier(name) and type(pattern) == "table", "invalid pattern")
    local channels, rows = {}, nil
    for voice, line in pairs(pattern) do
      assert(data.instruments[voice] and type(line) == "string", "invalid pattern channel")
      local cells = {}
      for cell in line:gmatch("%S+") do
        cells[#cells + 1] = token(cell)
      end
      assert(#cells > 0 and #cells % rows_per_bar == 0, "partial pattern bar")
      assert(not rows or rows == #cells, "uneven pattern channels")
      rows, channels[voice] = #cells, cells
    end
    assert(rows, "empty pattern")
    parsed[name], sizes[name] = channels, rows
  end

  sequence(data.order, 1, 96, "pattern order")
  local rows, used = 0, {}
  for _, name in ipairs(data.order) do
    assert(parsed[name], "unknown ordered pattern")
    rows, used[name] = rows + sizes[name], true
  end
  for name in pairs(parsed) do
    assert(used[name], "unused pattern " .. name)
  end
  integer(rows, rows_per_bar, 4800, "track rows")
  local offsets = M.positions(rows, data.tempo, data.rows_per_beat)
  local frames = data.duration_ms and math.floor(data.duration_ms * M.rate / 1000) or offsets[rows]
  assert(frames <= M.rate * 110, "track exceeds maximum duration")
  assert(
    frames > offsets[rows - rows_per_bar] and frames <= offsets[rows],
    "one-shot duration must intersect the last bar"
  )
  local bars = {}
  for i = 0, rows - rows_per_bar, rows_per_bar do
    bars[#bars + 1] = offsets[i]
  end
  return {
    data = data,
    voices = voices,
    patterns = parsed,
    sizes = sizes,
    offsets = offsets,
    rows = rows,
    rows_per_bar = rows_per_bar,
    samples = frames,
    bars = bars,
  }
end

function M.load(id)
  assert(identifier(id), "invalid track id")
  local track = M.parse(assert(fs.read("art/audio/music/" .. id .. ".lua")))
  assert(track.data.id == id, "track identity mismatch")
  return track
end

return M
