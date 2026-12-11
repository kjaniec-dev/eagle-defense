-- Helpers for the campaign chain tests (tests/sim/campaign_spec.lua,
-- tests/app/campaign_flow_spec.lua): a deterministic bot recording of a
-- stage built exactly as the app builds it (campaign.world_opts), and the
-- progression state of a world as plain data.

local sim = require("src.sim.sim")
local level = require("src.sim.level")
local levels = require("tools.lib.levels")
local replay = require("src.sim.replay")
local tuning = require("src.sim.tuning")
local campaign = require("src.sim.campaign")
local bot = require("src.app.stage_bot")

local C = {}

C.ACTIVE = tuning.load()
C.OPTS = { resolve_arena = levels.read_arena, resolve_stage = levels.read_stage }

-- A campaign seed whose stage 01 the bot clears in 2P under rules 2 with
-- player 2 out, player 1 at level 1 with a pickup (a chain with an out
-- player, a level and a statistic).
C.CHAIN_SEED = 11

-- A new session at `stage` (default 1) with the committed tuning.
function C.session(opts)
  opts = opts or {}
  return campaign.new_session({
    values = C.ACTIVE.values,
    seed = opts.seed or 1,
    stage = opts.stage or 1,
    players = opts.players or 2,
    lives = opts.lives,
    score = opts.score,
    level = opts.level,
    item_kinds = opts.item_kinds,
  })
end

-- The recording header and world the app would build for the session's
-- current stage.
function C.begin(session)
  local built = level.load_stage(session.stage, levels.read_stage)
  local o = campaign.world_opts(session)
  o.arena, o.tuning = built, C.ACTIVE.values
  local w = sim.new(o)
  local rec = replay.new_recording({
    name = ("campaign_stage%02d"):format(session.stage),
    stage = session.stage,
    players = session.players,
    stage_id = level.stage_id(built, session.players),
    rules = 2,
    carry = o.carry,
    item_kinds = o.item_kinds,
    seed = o.seed,
    tuning_id = tuning.id(C.ACTIVE.values, C.ACTIVE.version, 2),
    tuning_version = C.ACTIVE.version,
  })
  return rec, w
end

-- Plays the session's current stage with the stage bot, recording it, until
-- its outcome or `max_ticks`. Returns the recording (with a final
-- checkpoint) and the live world. Every tick's invariants are asserted.
function C.play(session, max_ticks)
  local rec, w = C.begin(session)
  local state = bot.new()
  while not w.outcome and w.tick < (max_ticks or 30000) do
    local frame = bot.frame(state, w)
    if session.players == 1 then
      frame[2] = { dir = nil, fire = false, fire_pressed = false }
    end
    sim.step(w, frame)
    replay.record(rec, frame, w)
    local bad = sim.violations(w)
    assert(#bad == 0, table.concat(bad, "; "))
    w.events:drain()
  end
  return replay.snapshot(rec, w), w
end

-- Every hashed progression field of a rules-2 world as plain data (the
-- tag-301 block of world.hash, G5_PLAN §5.9), plus each player tank's level
-- and shield, so two worlds can be compared field by field.
function C.progression(w)
  local p = w.prog
  local out = { players = {}, tanks = {} }
  for slot = 1, w.players do
    local e = p.players[slot]
    out.players[slot] = {
      lives = e.lives,
      out = e.out,
      score = e.score,
      next_extra = e.next_extra,
      kills = { unpack(e.kills) },
      pickups = e.pickups,
      stage_kills = { unpack(e.stage_kills) },
      stage_pickups = e.stage_pickups,
      entry_score = e.entry_score,
      capped = e.capped,
    }
  end
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" then
      out.tanks[t.slot] = { level = t.level, shield = t.shield, present = t.present }
    end
  end
  local u = p.powerup
  out.powerup = u and { id = u.id, kind = u.kind, x = u.x, y = u.y } or false
  out.next_powerup_id, out.carriers_spawned, out.drops =
    p.next_powerup_id, p.carriers_spawned, p.drops
  out.rng, out.clock, out.shovel_left = p.rng:get_state(), p.clock, p.shovel.left
  out.blocks = { unpack(p.shovel.blocks) }
  out.grenaded = { unpack(p.grenaded) }
  out.item_kinds = { unpack(w.item_kinds) }
  return out
end

return C
