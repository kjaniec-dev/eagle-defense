-- The live session recording behind F8 (G1 replays), kept compact
-- (R3 review P2-1 follow-up, owner decision 2026-12-02).
--
-- src/sim/replay.lua stores a recording as one Lua table per input run
-- ({ code, n }) and per checkpoint ({ tick, hash }): about 78 bytes of
-- retained heap per tick under the perf stress script, 2.8 MiB in a
-- 10-minute soak, far over the C7 budget of 256 KiB. That module is frozen
-- with the simulation (C8), so the app keeps its live recording here
-- instead:
--   * each distinct 6-character frame code gets a small index (at most
--     5 * 2 * 2 = 20 states per player, 400 codes in all);
--   * finished runs are packed into strings, CHUNK runs per string: the
--     code index in 2 bytes and the run length as a varint (7 bits per
--     byte), about 2.2 bytes per run;
--   * checkpoints are packed the same way: the tick in 4 bytes and the
--     8-character hash, 12 bytes each.
-- F8 unpacks everything into an ordinary replay table and hands it to
-- replay.snapshot, so a saved file is exactly what replay.record +
-- replay.snapshot produce for the same ticks (tests/app/session_recorder_
-- spec.lua proves it on every golden replay). The recording still grows
-- with play, as a full-session recording must, but by about 2 bytes per tick
-- under the stress script instead of 78.

local replay = require("src.sim.replay")
local sim = require("src.sim.sim")

local M = {}

M.CHUNK = 512 -- runs (and checkpoints) per packed string

local char, byte = string.char, string.byte
local floor = math.floor

function M.new(meta)
  local header = replay.new_recording(meta)
  return {
    header = header,
    every = header.checkpoint_every,
    index = {}, -- frame code -> index
    codes = {}, -- index -> frame code
    cur = 0, -- index of the current run (0: none yet)
    cur_n = 0,
    runs = {}, -- pending finished runs: index, length, index, length, ...
    runs_n = 0,
    run_chunks = {},
    cps = {}, -- pending checkpoints: tick, hash, ...
    cps_n = 0,
    cp_chunks = {},
    ticks = 0,
  }
end

local function varint(parts, v)
  while v >= 128 do
    parts[#parts + 1] = char(v % 128 + 128)
    v = floor(v / 128)
  end
  parts[#parts + 1] = char(v)
end

local function pack_runs(r)
  local parts = {}
  for i = 1, r.runs_n, 2 do
    local idx = r.runs[i]
    parts[#parts + 1] = char(floor(idx / 256), idx % 256)
    varint(parts, r.runs[i + 1])
  end
  r.run_chunks[#r.run_chunks + 1] = table.concat(parts)
  r.runs_n = 0
end

local function pack_cps(r)
  local parts = {}
  for i = 1, r.cps_n, 2 do
    local t = r.cps[i]
    parts[#parts + 1] =
      char(floor(t / 16777216) % 256, floor(t / 65536) % 256, floor(t / 256) % 256, t % 256)
    parts[#parts + 1] = r.cps[i + 1]
  end
  r.cp_chunks[#r.cp_chunks + 1] = table.concat(parts)
  r.cps_n = 0
end

local function finish_run(r)
  if r.cur_n > 0 then
    r.runs[r.runs_n + 1] = r.cur
    r.runs[r.runs_n + 2] = r.cur_n
    r.runs_n = r.runs_n + 2
    if r.runs_n >= 2 * M.CHUNK then
      pack_runs(r)
    end
  end
end

-- Appends one tick (its InputFrame and the resulting world), exactly as
-- replay.record does.
function M.record(r, frame, w)
  local code = replay.encode_frame(frame)
  local idx = r.index[code]
  if not idx then
    idx = #r.codes + 1
    r.codes[idx] = code
    r.index[code] = idx
  end
  if idx == r.cur then
    r.cur_n = r.cur_n + 1
  else
    finish_run(r)
    r.cur, r.cur_n = idx, 1
  end
  r.ticks = r.ticks + 1
  if w.tick % r.every == 0 then
    local hash = sim.hash(w)
    assert(#hash == 8, "session recorder: checkpoint hashes have 8 characters")
    r.cps[r.cps_n + 1] = w.tick
    r.cps[r.cps_n + 2] = hash
    r.cps_n = r.cps_n + 2
    if r.cps_n >= 2 * M.CHUNK then
      pack_cps(r)
    end
  end
end

-- The recording so far as an ordinary replay table (header, frames and the
-- checkpoints on the grid), like the live table of replay.record.
function M.full(r)
  local out = replay.new_recording(r.header)
  local frames, checkpoints = out.frames, out.checkpoints
  for _, s in ipairs(r.run_chunks) do
    local i, n = 1, #s
    while i <= n do
      local hi, lo = byte(s, i, i + 1)
      i = i + 2
      local v, mul = 0, 1
      while true do
        local b = byte(s, i)
        i = i + 1
        if b >= 128 then
          v = v + (b - 128) * mul
          mul = mul * 128
        else
          v = v + b * mul
          break
        end
      end
      frames[#frames + 1] = { r.codes[hi * 256 + lo], v }
    end
  end
  for i = 1, r.runs_n, 2 do
    frames[#frames + 1] = { r.codes[r.runs[i]], r.runs[i + 1] }
  end
  if r.cur_n > 0 then
    frames[#frames + 1] = { r.codes[r.cur], r.cur_n }
  end
  for _, s in ipairs(r.cp_chunks) do
    for i = 1, #s, 12 do
      local a, b, c, d = byte(s, i, i + 3)
      checkpoints[#checkpoints + 1] = { ((a * 256 + b) * 256 + c) * 256 + d, s:sub(i + 4, i + 11) }
    end
  end
  for i = 1, r.cps_n, 2 do
    checkpoints[#checkpoints + 1] = { r.cps[i], r.cps[i + 1] }
  end
  return out
end

-- An independent, complete copy at world w's current tick (F8): exactly
-- replay.snapshot of the equivalent replay.record recording.
function M.snapshot(r, w)
  return replay.snapshot(M.full(r), w)
end

return M
