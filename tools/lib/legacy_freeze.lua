-- Legacy (rules 1) behaviour probe, shared by tools/freeze_legacy.lua and
-- tests/sim/rules_compat_spec.lua (G5_PLAN §4.1, §7.2).
--
-- For one replay it records everything observable about a run, not only
-- the state hash: the checkpoint hashes, the RNG state at every checkpoint
-- tick, the total number of RNG draws (every draw goes through
-- Rng:next_u32, rejection retries included) and a digest of the complete
-- event stream (every event of every tick, every field, in a canonical key
-- order, folded into a 32-bit hash). Tools and tests only; the simulation
-- never requires this module.

local hash = require("src.core.hash")
local rng_mod = require("src.core.rng")
local replay = require("src.sim.replay")

local M = {}

-- Canonical text of a plain-data value: table keys sorted (numbers before
-- strings), integers without a fraction, strings quoted.
local function canon(v, out)
  local t = type(v)
  if t == "table" then
    local keys = {}
    for k in pairs(v) do
      keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
      local ta, tb = type(a), type(b)
      if ta ~= tb then
        return ta == "number"
      end
      return a < b
    end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
      canon(k, out)
      out[#out + 1] = "="
      canon(v[k], out)
      out[#out + 1] = ","
    end
    out[#out + 1] = "}"
  elseif t == "number" then
    if v == math.floor(v) then
      out[#out + 1] = ("%d"):format(v)
    else
      out[#out + 1] = ("%.17g"):format(v)
    end
  elseif t == "string" then
    out[#out + 1] = ("%q"):format(v)
  elseif t == "boolean" then
    out[#out + 1] = v and "true" or "false"
  else
    error("legacy_freeze: unsupported event value of type " .. t)
  end
end

-- Canonical text of one event.
function M.canonical(event)
  local out = {}
  canon(event, out)
  return table.concat(out)
end

local function total_ticks(r)
  local n = 0
  for _, run in ipairs(r.frames) do
    n = n + run[2]
  end
  return n
end

-- Probes a replay run. Returns a record
--   { checkpoints = { "tick:hash" }, rng = { "tick:state" }, final = "hash",
--     events = <count>, events_digest = "8 hex", rng_draws = <n> }
-- or nil and an error. opts as replay.run (resolve_arena, resolve_stage);
-- opts.active is the active tuning ({ values, version, id }).
function M.probe(r, active, opts)
  opts = opts or {}
  local proto = getmetatable(rng_mod.new(1)).__index
  local original = proto.next_u32
  local draws = 0
  proto.next_u32 = function(self)
    draws = draws + 1
    return original(self)
  end
  local every, last = r.checkpoint_every, total_ticks(r)
  local rng_states, count = {}, 0
  local digest = hash.new()
  local ok, res, err = pcall(replay.run, r, active, {
    resolve_arena = opts.resolve_arena,
    resolve_stage = opts.resolve_stage,
    on_tick = function(w, tick, events)
      digest:int(tick):int(#events)
      for _, e in ipairs(events) do
        digest:str(M.canonical(e))
        count = count + 1
      end
      if tick % every == 0 or tick == last then
        rng_states[#rng_states + 1] = ("%d:%d"):format(tick, w.rng:get_state())
      end
    end,
  })
  proto.next_u32 = original
  if not ok then
    error(res, 0)
  end
  if not res then
    return nil, err
  end
  local cps = {}
  for i, cp in ipairs(res.checkpoints) do
    cps[i] = ("%d:%s"):format(cp[1], cp[2])
  end
  return {
    checkpoints = cps,
    rng = rng_states,
    final = res.final,
    events = count,
    events_digest = digest:hex(),
    rng_draws = draws,
  }
end

return M
