-- Campaign diagnostics (G7_PLAN §6.3, clarification F1). The gate tier runs
-- here: every listed stage x {1P, 2P} x campaign seed 1 x 2,400 ticks,
-- structural checks only. Positive controls inject each blocking failure and
-- require that it is reported; the instruments are frozen by fingerprint.

local diag = require("tools.lib.campaign_diag")
local bots = require("tools.lib.diag_bots")
local stage_bot = require("src.app.stage_bot")
local sim = require("src.sim.sim")
local stage = require("src.sim.stage")
local level = require("src.sim.level")
local campaign = require("src.sim.campaign")
local tuning = require("src.sim.tuning")
local levels = require("tools.lib.levels")
local fs = require("tools.lib.fs")

local ACTIVE = tuning.load()
local U = 128 -- units per half-tile

-- Changing seeds, budgets, thresholds, bots or profiles changes these
-- fingerprinted files: that needs its own commit that states the reason and
-- re-runs the affected diagnostics (G7_PLAN §6.3).
local FINGERPRINT = "c20218dd81bf3c2becd447d6d9f2ae3654340e884fe76cd4d7596d38dfa1dcad"

-- `fn` replaces module[name] while body runs; body's result is returned.
local function patched(module, name, fn, body)
  local real = module[name]
  module[name] = fn(real)
  local ok, res = pcall(body)
  module[name] = real
  assert(ok, res)
  return res
end

local function one(extra)
  local opts = { tier = "gate", stages = { 1 }, players = { 1 } }
  for k, v in pairs(extra or {}) do
    opts[k] = v
  end
  return diag.execute(opts)
end

local function blocked_with(report, what)
  for _, b in ipairs(report.blocking) do
    if b:find(what, 1, true) then
      return true
    end
  end
  return false
end

describe("campaign diagnostics: frozen policy", function()
  it("is the unified contract", function()
    local p = diag.POLICY
    assert.are.equal(3, p.rules)
    assert.are.same({ 1 }, p.gate.seeds)
    assert.are.equal(2400, p.gate.ticks)
    assert.are.same({ "E0" }, p.gate.profiles)
    local seeds = {}
    for i = 1, 16 do
      seeds[i] = i
    end
    assert.are.same(seeds, p.extended.seeds)
    assert.are.same({ "E0", "E1", "E2" }, p.extended.profiles)
    assert.are.same({ { "HUNT", "GUARD" }, { "HUNT", "PAIR" } }, p.extended.bots)
  end)

  it("budgets max(3 x T, 3 minutes) with T1P or T2P", function()
    assert.are.equal(3 * 110 * 60, diag.budget(1, 1))
    assert.are.equal(3 * 70 * 60, diag.budget(1, 2))
    assert.are.equal(3 * 95 * 60, diag.budget(2, 2))
    assert.are.equal(10800, math.max(10800, 3 * 60 * 60))
  end)

  it("builds legal entry carries", function()
    for _, profile in ipairs({ "E0", "E1", "E2" }) do
      for players = 1, 2 do
        assert(campaign.check_carry(diag.carry(profile, players), players, ACTIVE.values))
      end
    end
    local solo = diag.carry("SOLO2P", 2)
    assert(campaign.check_carry(solo, 2, ACTIVE.values))
    assert.are.same({ 3, 1, 0, 0 }, { solo[1].lives, solo[1].level, solo[2].lives, solo[2].level })
    assert.are.equal(9, diag.carry("E2", 1)[1].lives)
    assert.are.equal(3, diag.carry("E2", 1)[1].level)
  end)

  it("is frozen by the fingerprint of the instrument files", function()
    assert.are.equal(FINGERPRINT, diag.fingerprint())
  end)
end)

describe("campaign diagnostics: the gate tier", function()
  local report

  setup(function()
    report = diag.execute({ tier = "gate" })
  end)

  it("runs every listed stage in 1P and 2P with no blocking failure", function()
    assert.are.same({}, report.blocking)
    local cells = {}
    for _, r in ipairs(report.runs) do
      cells[#cells + 1] = ("%d:%d:%s:%s:%d"):format(r.stage, r.players, r.profile, r.bot, r.seed)
      assert.is_true(r.ticks > 600 and r.ticks <= 2400, cells[#cells])
      assert.is_true(r.metrics.spawned > 0)
    end
    local want = {}
    for _, id in ipairs(campaign.stages()) do
      for players = 1, 2 do
        want[#want + 1] = ("%d:%d:E0:HUNT:1"):format(id, players)
      end
    end
    assert.are.same(want, cells)
    assert.are.equal(#want, report.determinism_reruns)
  end)

  it("reports structure only: no heuristic flags", function()
    assert.are.same({}, report.flags)
    assert.are.same({}, report.soft)
  end)

  it("seeds each world as the app does", function()
    assert.are.equal(campaign.stage_seed(1, 2), diag.world_seed(1, 2))
  end)
end)

describe("campaign diagnostics: positive controls", function()
  it("reports an invariant violation", function()
    local report = patched(sim, "violations", function(real)
      return function(w)
        local out = real(w)
        if w.tick == 50 then
          out[#out + 1] = "injected"
        end
        return out
      end
    end, one)
    assert.is_true(blocked_with(report, "invariant at tick 50: injected"))
  end)

  it("reports a simulation error", function()
    local report = patched(sim, "step", function(real)
      return function(w, frame)
        if w.tick == 30 then
          error("injected crash")
        end
        return real(w, frame)
      end
    end, one)
    assert.is_true(blocked_with(report, "simulation error"))
    assert.is_true(blocked_with(report, "injected crash"))
  end)

  it("reports a nondeterministic rerun", function()
    local calls = 0
    local report = patched(sim, "step", function(real)
      return function(w, frame)
        if w.tick == 100 then
          calls = calls + 1
          if calls == 1 then
            w.rng:next_u32()
          end
        end
        return real(w, frame)
      end
    end, one)
    assert.is_true(blocked_with(report, "determinism"))
  end)

  it("reports a spawner that breaks its contract", function()
    local report = patched(stage, "spawner_phase", function(real)
      return function(w, emit)
        real(w, emit)
        -- the bug: the first marker is never placed (roster and rotation
        -- stay consistent, so no world invariant notices)
        if w.tick == 1 then
          local sp = w.spawner
          sp.marker, sp.cooldown, sp.next, sp.rot = nil, 0, 1, 1
        end
      end
    end, one)
    assert.is_true(blocked_with(report, "spawner contract"))
  end)

  it("reports invalid content", function()
    local report = one({
      read_stage = function(id)
        local text = levels.read_stage(id)
        return (text:gsub('env = "classic"', 'env = "winter"', 1))
      end,
    })
    assert.is_true(blocked_with(report, "content: env:"))
    report = one({
      read_stage = function()
        return "return {}"
      end,
    })
    assert.is_true(#report.blocking > 0)
    assert.are.equal(0, #report.runs)
  end)
end)

-- A rules-3 stage-01 world with the players present and one enemy placed by
-- the test at half-tile (col, row).
local function arranged(col, row)
  local built = level.load_stage(1, levels.read_stage)
  local w = sim.new({
    arena = built,
    tuning = ACTIVE.values,
    seed = 1,
    players = 1,
    rules = 3,
    carry = diag.carry("E0", 1),
  })
  local idle = { {}, {} }
  for slot = 1, 2 do
    idle[slot] = { dir = nil, fire = false, fire_pressed = false }
  end
  for _ = 1, 200 do
    sim.step(w, idle)
  end
  local me, enemy
  local kept = {}
  for _, t in ipairs(w.tanks) do
    if t.kind == "player" then
      me = t
      kept[#kept + 1] = t
    elseif not enemy then
      enemy = t
      kept[#kept + 1] = t
    end
  end
  assert(me and me.present and enemy)
  w.tanks, w.bullets = kept, {}
  enemy.x, enemy.y = col * U, row * U
  return w, me, enemy
end

describe("campaign diagnostics: bots", function()
  it("HUNT is the app's stage bot with power-up collection", function()
    local w = arranged(0, 0)
    local a = bots.new("HUNT"):frame(w)
    local b = stage_bot.frame(stage_bot.new({ collect = true }), w)
    assert.are.same(b, a)
  end)

  it("GUARD hunts while the HQ is not threatened", function()
    local w = arranged(0, 0)
    local a = bots.new("GUARD"):frame(w)
    local b = stage_bot.frame(stage_bot.new({ collect = true }), w)
    assert.are.same(b, a)
  end)

  it("GUARD shoots an aligned threat whose line does not cross the HQ", function()
    local w, me = arranged(0, 24) -- left of player 1, same row, near the HQ
    me.facing = "left"
    local f = bots.new("GUARD"):frame(w)
    assert.is_true(f[1].fire_pressed)
  end)

  it("GUARD never fires across the HQ", function()
    local w, me = arranged(18, 24) -- beyond the HQ, in line with player 1
    local bot = bots.new("GUARD")
    for _ = 1, 3 do
      me.facing = "right"
      local f = bot:frame(w)
      assert.is_false(f[1].fire_pressed)
    end
  end)

  it("GUARD returns to its spawn post when the threat is not in its line", function()
    local w, me = arranged(12, 12) -- in line with the enclosure, far from P1
    me.x, me.y = 0, 24 * U
    local f = bots.new("GUARD"):frame(w)
    assert.are.equal("right", f[1].dir)
    assert.is_false(f[1].fire_pressed)
  end)

  -- Regression: turning is also a driving step, so a bot that reaches its
  -- post from above must not be pushed out of it again by facing up.
  it("GUARD settles on its post and fires up its lane, from either side", function()
    for _, offset in ipairs({ -100, 0 }) do
      local w, me = arranged(12, 12)
      me.y = me.spawn_y + offset
      local bot = bots.new("GUARD")
      local shots = 0
      for _ = 1, 120 do
        w.prog.clock = 100 -- the threat stays where the test put it
        sim.step(w, bot:frame(w))
        for _, e in ipairs(w.events:drain()) do
          shots = shots + ((e.type == "shot" and e.tank == me.id) and 1 or 0)
        end
      end
      assert.is_true(shots >= 2, "offset " .. offset .. ": " .. shots .. " shots")
      assert.are.equal("up", me.facing)
      assert.is_true(math.abs(me.y - me.spawn_y) < 2 * U)
    end
  end)

  it("PAIR runs HUNT in slot 1 and GUARD in slot 2", function()
    assert.are.same({ [2] = true }, bots.new("PAIR").guard)
    assert.are.same({ [1] = true, [2] = true }, bots.new("GUARD").guard)
    assert.are.same({}, bots.new("HUNT").guard)
    assert.has_error(function()
      bots.new("OTHER")
    end)
  end)
end)

local function run_record(over)
  local r = {
    stage = 1,
    players = 1,
    seed = 1,
    profile = "E2",
    bot = "HUNT",
    ticks = 3000,
    outcome = "victory",
    metrics = { destroyed = 20, max_deferral = 0, deferral_total = 0, max_gap = 0 },
    flags = {},
  }
  for k, v in pairs(over) do
    r[k] = v
  end
  return r
end

describe("campaign diagnostics: flags", function()
  it("needs two seeds for an inaccessible enemy or a bad spawn", function()
    local one_seed = { run_record({ flags = { h3 = true, h4 = true } }) }
    assert.are.same({}, (diag.aggregate(one_seed)))
    local two = {
      run_record({ flags = { h3 = true, h4 = true } }),
      run_record({ seed = 2, flags = { h3 = true, h4 = true } }),
    }
    local flags = diag.aggregate(two)
    assert.are.equal(2, #flags)
    assert.matches("H3 stage 01", flags[1])
    assert.matches("H4 stage 01", flags[2])
  end)

  it("lists stalls, timeouts and failed drops per run", function()
    local flags = diag.aggregate({
      run_record({ seed = 3, flags = { stall = true } }),
      run_record({ seed = 4, flags = { timeout = true } }),
      run_record({ seed = 5, profile = "E0", flags = { drop_failed = true } }),
    })
    assert.are.equal(3, #flags)
    assert.matches("H5 .*seed 3", flags[1])
    assert.matches("H5 .*seed 4", flags[2])
    assert.matches("H6 .*seed 5", flags[3])
  end)

  it("measures lifetimes, idling and stalls on a real run", function()
    local built = level.load_stage(1, levels.read_stage)
    local spec = { stage = 1, players = 1, seed = 1, profile = "E2", bot = "HUNT", ticks = 7000 }
    -- a bot that does nothing against enemies frozen in place
    local r = patched(bots, "new", function()
      return function()
        return {
          guard = {},
          frame = function(_, w)
            w.prog.clock = 100
            local f = {}
            for slot = 1, 2 do
              f[slot] = { dir = nil, fire = false, fire_pressed = false }
            end
            return f
          end,
        }
      end
    end, function()
      return diag.run(spec, { built = built, tuning = ACTIVE })
    end)
    assert.are.same({}, r.blocking)
    assert.is_true(r.metrics.max_lifetime >= 5400)
    assert.is_true(r.metrics.idle_enemies >= 1)
    assert.is_true(r.flags.h3)
    assert.is_true(r.flags.stall)
    assert.is_true(r.flags.timeout)
  end)
end)

describe("tools/campaign_diag.lua", function()
  local function run(args)
    local p = assert(io.popen("luajit tools/campaign_diag.lua " .. args .. " 2>&1; echo rc=$?"))
    local out = p:read("*a")
    p:close()
    return out
  end

  it("writes a report that states the executed matrix", function()
    local dir = os.tmpname()
    os.remove(dir)
    local out = run(
      "--tier=extended --stages=1 --players=1 --seeds=1-2 --profiles=E1 --bots=GUARD"
        .. " --ticks=600 --no-chain --out="
        .. dir
    )
    assert.matches("rc=0", out)
    local text = assert(fs.read(dir .. "/extended.md"))
    assert.matches("stages: 1\n", text)
    assert.matches("players: 1\n", text)
    assert.matches("seeds: 1, 2\n", text)
    assert.matches("profiles: E1\n", text)
    assert.matches("bots: GUARD\n", text)
    assert.matches("runs: 2 %(plus 1 determinism rerun", text)
    assert.matches("tick limit: 600 %(override", text)
    assert.matches(diag.fingerprint(), text)
    os.remove(dir .. "/extended.md")
    os.execute("rmdir " .. dir)
  end)

  it("rejects bad arguments", function()
    for _, bad in ipairs({ "--tier=full", "--stages=0", "--bots=ACE", "--seeds=x", "--nope" }) do
      assert.matches("rc=2", run(bad))
    end
  end)
end)
