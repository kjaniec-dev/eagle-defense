-- Optional application frame limiter (G4 refresh-rate independence).
--
-- Rendering only: the simulation runs at its fixed 60 Hz step whatever the
-- frame rate (src/core/loop.lua), so a limit changes how often a frame is
-- drawn and presented, never the game. Off unless the player (or a test)
-- asks for one (`--fps-limit=N`; player-facing settings come with G8).
-- Pure Lua: the caller supplies the clock and does the sleeping.
--
-- Frames start on a grid of `1 / limit_hz` seconds. After each present
-- the caller asks for the delay until the next frame's start:
--   * on time: sleep until that start; the grid keeps the average rate
--     exactly at the limit, and an oversleep is absorbed by the next frame
--   * late by less than one period: no sleep; the next start stays on
--     the grid (the average rate is kept)
--   * late by one period or more (a stall): no sleep, and the grid
--     restarts at the current time, so the limiter never runs a burst of
--     unthrottled frames to "catch up" frames that were never drawn

local M = {}

M.MIN_HZ = 30
M.MAX_HZ = 1000

local Pacer = {}
Pacer.__index = Pacer

function M.new(limit_hz)
  assert(
    type(limit_hz) == "number" and limit_hz >= M.MIN_HZ and limit_hz <= M.MAX_HZ,
    "frame limit must be a number of Hz in [30, 1000]"
  )
  -- `start`: when the next frame is scheduled to start (nil before the
  -- first present)
  return setmetatable({ hz = limit_hz, period = 1 / limit_hz, start = nil }, Pacer)
end

-- Seconds to wait at clock `now` (right after a present) before the next
-- frame starts; 0 when the frame is already due.
function Pacer:delay(now)
  local start = self.start
  if start == nil then
    start = now + self.period -- the grid starts at the first present
  elseif now - start >= self.period then
    start = now -- a stall: restart the grid, no burst
  end
  self.start = start + self.period
  if start > now then
    return start - now
  end
  return 0
end

return M
