local args = require("src.app.args")

describe("app.args", function()
  it("parses smoke options", function()
    local o = args.parse({ "--smoke=120", "--smoke-out=/tmp/x.png" })
    assert.are.equal(120, o.smoke)
    assert.are.equal("/tmp/x.png", o.smoke_out)
  end)

  it("parses the window size", function()
    local o = args.parse({ "--window=1366x768" })
    assert.are.equal(1366, o.window_w)
    assert.are.equal(768, o.window_h)
    assert.has_error(function()
      args.parse({ "--window=big" })
    end)
  end)

  it("parses the presentation mode and rejects unknown modes", function()
    assert.are.equal("fit", args.parse({ "--scale-mode=fit" }).scale_mode)
    assert.are.equal("integer", args.parse({ "--scale-mode=integer" }).scale_mode)
    assert.is_nil(args.parse({}).scale_mode)
    assert.has_error(function()
      args.parse({ "--scale-mode=stretch" })
    end)
  end)

  it("defaults to interactive mode", function()
    assert.is_nil(args.parse({}).smoke)
    assert.is_nil(args.automated(args.parse({})))
  end)

  it("names the automated modes that ignore keyboard shortcuts (N1)", function()
    assert.are.equal("smoke", args.automated(args.parse({ "--smoke=120" })))
    assert.are.equal("perf", args.automated(args.parse({ "--perf=600" })))
    assert.are.equal("soak", args.automated(args.parse({ "--soak=600" })))
    assert.are.equal("shader-check", args.automated(args.parse({ "--shader-check=all" })))
    assert.are.equal("render-check", args.automated(args.parse({ "--render-check=x.replay" })))
    -- the review-capture scripts run as smoke runs
    assert.are.equal("smoke", args.automated(args.parse({ "--smoke=406", "--script=showcase" })))
    assert.is_nil(args.automated(args.parse({ "--arena=g1_arena", "--preset=cinematic" })))
  end)

  it("parses --inject-keys for the automated modes only", function()
    local o = args.parse({ "--smoke=120", "--inject-keys=f3,f4,1@60" })
    assert.are.same({ tick = 60, keys = { "f3", "f4", "1" } }, o.inject_keys)
    assert.has_error(function()
      args.parse({ "--inject-keys=f3@60" }) -- interactive play: refused
    end)
    for _, bad in ipairs({ "--inject-keys=f3", "--inject-keys=@60", "--inject-keys=f3@x" }) do
      assert.has_error(function()
        args.parse({ "--smoke=120", bad })
      end)
    end
  end)

  it("parses the optional frame limit (default off) and vsync", function()
    assert.is_nil(args.parse({}).fps_limit)
    assert.are.equal(144, args.parse({ "--fps-limit=144" }).fps_limit)
    assert.are.equal(30, args.parse({ "--fps-limit=30" }).fps_limit)
    assert.is_nil(args.parse({ "--fps-limit=off" }).fps_limit)
    for _, bad in ipairs({ "0", "29", "1001", "60.5", "x", "" }) do
      assert.has_error(function()
        args.parse({ "--fps-limit=" .. bad })
      end)
    end
    assert.is_false(args.parse({ "--vsync=off" }).vsync)
    assert.is_true(args.parse({ "--vsync=on" }).vsync)
  end)

  it("rejects invalid tick counts", function()
    for _, bad in ipairs({ "--smoke=0", "--smoke=abc", "--smoke=1.5" }) do
      assert.has_error(function()
        args.parse({ bad })
      end)
    end
  end)

  it("parses --render-check-ticks with --render-check only (G4 review P2-3)", function()
    local o = args.parse({ "--render-check=r.lua", "--render-check-ticks=360" })
    assert.are.same({ "r.lua", 360 }, { o.render_check, o.render_check_ticks })
    for _, bad in ipairs({ "0", "-1", "1.5", "x" }) do
      assert.has_error(function()
        args.parse({ "--render-check=r.lua", "--render-check-ticks=" .. bad })
      end)
    end
    assert.has_error(function()
      args.parse({ "--smoke=10", "--render-check-ticks=360" })
    end, "--render-check-ticks applies to --render-check only")
  end)

  it("parses --arena and refuses unknown arenas", function()
    assert.are.equal("g1_arena", args.parse({ "--arena=g1_arena" }).arena)
    assert.are.equal("g2_terrain", args.parse({ "--arena=g2_terrain" }).arena)
    assert.are.equal("g3_showcase", args.parse({ "--arena=g3_showcase" }).arena)
    assert.is_nil(args.parse({}).arena)
    assert.are.equal("g2_terrain", args.DEFAULT_ARENA)
    -- the showcase is appended after the existing two (G3-D3)
    assert.are.same({ "g2_terrain", "g1_arena", "g3_showcase" }, args.ARENAS)
    assert.has_error(function()
      args.parse({ "--arena=campaign_01" })
    end)
  end)

  it("has one smoke script per arena and requires the arena", function()
    assert.has_error(function()
      args.smoke_frame(1)
    end)
    -- terrain arena: P1 up 30 ticks, released, right 30 ticks, released;
    -- P2 never moves and presses fire every 20 ticks from tick 1
    local f = args.smoke_frame(1, "g2_terrain")
    assert.are.same({ "up", nil, true }, { f[1].dir, f[2].dir, f[2].fire_pressed })
    assert.is_nil(args.smoke_frame(31, "g2_terrain")[1].dir)
    assert.are.equal("right", args.smoke_frame(61, "g2_terrain")[1].dir)
    assert.is_nil(args.smoke_frame(91, "g2_terrain")[1].dir)
    assert.is_true(args.smoke_frame(101, "g2_terrain")[2].fire_pressed)
    assert.is_false(args.smoke_frame(102, "g2_terrain")[2].fire_pressed)
    -- showcase: P1 fires at tick 1 and drives up 60 ticks; P2 up 30 ticks,
    -- right 30 ticks, then fires at ticks 65 and 95
    f = args.smoke_frame(1, "g3_showcase")
    assert.are.same({ "up", true, "up" }, { f[1].dir, f[1].fire_pressed, f[2].dir })
    assert.is_nil(args.smoke_frame(61, "g3_showcase")[1].dir)
    assert.are.equal("right", args.smoke_frame(31, "g3_showcase")[2].dir)
    assert.is_nil(args.smoke_frame(61, "g3_showcase")[2].dir)
    assert.is_true(args.smoke_frame(65, "g3_showcase")[2].fire_pressed)
    assert.is_true(args.smoke_frame(95, "g3_showcase")[2].fire_pressed)
    assert.is_false(args.smoke_frame(96, "g3_showcase")[2].fire_pressed)
    assert.are.same(args.smoke_frame(70, "g3_showcase"), args.smoke_frame(70, "g3_showcase"))
  end)

  it("produces deterministic scripted smoke input", function()
    assert.are.same(args.smoke_frame(10, "g1_arena"), args.smoke_frame(10, "g1_arena"))
    assert.are.same(
      { "up", "left" },
      { args.smoke_frame(1, "g1_arena")[1].dir, args.smoke_frame(1, "g1_arena")[2].dir }
    )
    assert.are.same(
      { "right", "up" },
      { args.smoke_frame(61, "g1_arena")[1].dir, args.smoke_frame(61, "g1_arena")[2].dir }
    )
    -- one press per scripted shot, fire held for 3 ticks
    assert.are.same(
      { true, true },
      { args.smoke_frame(1, "g1_arena")[1].fire_pressed, args.smoke_frame(3, "g1_arena")[1].fire }
    )
    assert.are.same(
      { false, false },
      { args.smoke_frame(2, "g1_arena")[1].fire_pressed, args.smoke_frame(4, "g1_arena")[1].fire }
    )
  end)
end)

describe("app.args --rules", function()
  it("parses 1 and 2 for a stage and leaves it unset otherwise", function()
    assert.is_nil(args.parse({}).rules)
    assert.is_nil(args.parse({ "--stage=1" }).rules)
    assert.are.equal(1, args.parse({ "--stage=1", "--rules=1" }).rules)
    assert.are.equal(2, args.parse({ "--stage=2", "--players=2", "--rules=2" }).rules)
    assert.are.equal(2, args.parse({ "--rules=2", "--stage=1" }).rules)
    assert.are.equal(3, args.parse({ "--stage=1", "--rules=3" }).rules)
    assert.is_nil(args.parse({ "--stage=1" }).rules) -- absent: the app default (3)
  end)

  it("rejects every other value with a usage error naming it and the supported set", function()
    local bad =
      { "0", "4", "-1", "2.5", "02", "+2", "2.0", "1e0", "0x2", "two", "", "99999999999999999999" }
    for _, value in ipairs(bad) do
      local ok, err = pcall(args.parse, { "--stage=1", "--rules=" .. value })
      assert.is_false(ok, value)
      assert.is_truthy(err:find("--rules: unsupported rules profile", 1, true), err)
      assert.is_truthy(err:find("(supported: 1, 2, 3)", 1, true), err)
    end
  end)

  it("alone opens the campaign at its first stage; arenas have no rules profile", function()
    local o = args.parse({ "--rules=2" })
    assert.are.equal(2, o.rules)
    assert.are.equal(args.STAGES[1], o.stage)
    assert.are.equal(1, o.players)
    assert.are.equal(2, args.parse({ "--rules=2", "--players=2" }).players)
    assert.are.equal(1, args.parse({ "--rules=1" }).rules) -- the legacy stage
    for _, bad in ipairs({
      { "--arena=g1_arena", "--rules=1" },
      { "--arena=g1_arena", "--rules=2" },
      { "--smoke=10", "--script=showcase", "--rules=2" },
    }) do
      local ok, err = pcall(args.parse, bad)
      assert.is_false(ok, table.concat(bad, " "))
      assert.matches("arenas have no rules profile", err)
    end
  end)
end)

describe("app.args dev entry (G5_PLAN §6.5)", function()
  it("parses --lives, --score, --level and --powerups with a stage", function()
    local o = args.parse({
      "--stage=2",
      "--lives=1",
      "--score=19800",
      "--level=3",
      "--powerups=helmet,shovel,clock",
    })
    assert.are.equal(1, o.lives)
    assert.are.equal(19800, o.score)
    assert.are.equal(3, o.level)
    assert.are.same({ "helmet", "shovel", "clock" }, o.powerups)
    assert.are.equal(args.STAGES[1], args.parse({ "--rules=2", "--lives=9" }).stage)
    local none = args.parse({ "--stage=1" })
    assert.is_nil(none.lives)
    assert.is_nil(none.score)
    assert.is_nil(none.level)
    assert.is_nil(none.powerups)
    assert.are.same({ "tank" }, args.parse({ "--stage=1", "--powerups=tank" }).powerups)
  end)

  it("rejects out-of-range and malformed values with a clear usage error", function()
    local bad = {
      { "--lives=0", "--lives expects an integer 1..9" },
      { "--lives=10", "--lives expects an integer 1..9" },
      { "--lives=two", "--lives expects" },
      { "--lives=02", "--lives expects" },
      { "--score=-1", "--score expects an integer 0..999999" },
      { "--score=1000000", "--score expects an integer 0..999999" },
      { "--score=1.5", "--score expects" },
      { "--level=4", "--level expects an integer 0..3" },
      { "--level=-1", "--level expects" },
      { "--powerups=gun", "--powerups expects up to 3 of star" },
      { "--powerups=star,grenade,helmet,clock", "--powerups expects up to 3 of star" },
      { "--powerups=", "--powerups expects" },
      { "--powerups=star,,tank", "--powerups expects" },
      { "--powerups=Star", "--powerups expects" },
    }
    for _, case in ipairs(bad) do
      local ok, err = pcall(args.parse, { "--stage=1", case[1] })
      assert.is_false(ok, case[1])
      assert.is_truthy(err:find(case[2], 1, true), case[1] .. ": " .. tostring(err))
    end
  end)

  it("needs a stage (or --rules) and rules 2", function()
    for _, opt in ipairs({ "--lives=2", "--score=5", "--level=1", "--powerups=star" }) do
      local ok, err = pcall(args.parse, { opt })
      assert.is_false(ok, opt)
      assert.matches("needs a campaign stage", err)
      assert.is_false(pcall(args.parse, { "--arena=g1_arena", opt }))
      local ok1, err1 = pcall(args.parse, { "--stage=1", "--rules=1", opt })
      assert.is_false(ok1, opt)
      assert.matches("rules 2 or 3 option", err1)
      assert.is_true(pcall(args.parse, { "--stage=1", "--rules=2", opt }))
      assert.is_true(pcall(args.parse, { "--rules=2", opt }))
    end
  end)

  it("takes its stages from config/campaign.lua", function()
    assert.are.same(require("src.sim.campaign").stages(), args.STAGES)
    for id = 1, 20 do
      assert.are.equal(id, args.parse({ "--stage=" .. id }).stage)
    end
    assert.is_false(pcall(args.parse, { "--stage=21" }))
  end)
end)

describe("app.args --restart-profile (G5 F5)", function()
  it("is opt-in", function()
    assert.is_nil(args.parse({}).restart_profile)
    assert.is_nil(args.parse({ "--stage=1" }).restart_profile)
    assert.is_true(args.parse({ "--restart-profile" }).restart_profile)
    assert.is_true(args.parse({ "--stage=1", "--restart-profile" }).restart_profile)
  end)
end)
