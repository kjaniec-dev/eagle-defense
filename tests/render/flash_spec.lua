-- Flash control (G3_PLAN §18.5 C5, R2 fix pass §18.13 T1; ART_DIRECTION
-- §2.6): three modes, full, reduced and off, from the CLI (--flash) and F10.
--   * Every effect frame with a full-bright area (derived here from the
--     built fx atlas, so new art cannot add one silently) is mapped away in
--     reduced and off.
--   * Off also removes the transient flashes (explosion flash, muzzle
--     flash, cancel burst, dummy hit flash, marker pulse) but keeps the
--     essential feedback: projectiles, impacts, sparks, debris, the
--     fireball, smoke, the dust ring, scorch and the respawn effect.
--   * A mode change applies to effects that are already running.
--   * The mode never changes what is spawned, so the particle caps hold in
--     every mode.

local artbuild = require("tools.lib.artbuild")
local fs = require("tools.lib.fs")
local fx = require("src.render.fx")
local args = require("src.app.args")
local arena_state = require("src.app.states.arena")
local arena_view = require("src.render.arena_view")
local layout = require("src.render.layout")
local presentation = require("src.render.presentation")
local levels = require("tools.lib.levels")
local gfx_stub = require("tests.render.gfx_stub")
local H = require("tests.sim.helpers")

-- A frame has a full-bright area when it holds at least this many white
-- pixels (a muzzle star or a cancel burst has 5; the explosion flash 100+).
local FULL_BRIGHT = 8

-- Sprites that are not transient flashes: gameplay sprites, single-pixel
-- sparks, derived shadows and the dummy hit flash (hitflash_frame).
local NOT_FX = {
  bullet_v = true,
  bullet_h = true,
  trail_v = true,
  trail_h = true,
  dot = true,
}

local out = artbuild.build(function(p)
  return fs.read(p)
end)
local WHITE = out.palette.index.white

local function whites(grid)
  local n = 0
  for i = 1, grid.w * grid.h do
    if grid.px[i] == WHITE then
      n = n + 1
    end
  end
  return n
end

-- white pixel count per "name/variant/dir/frame" (frame 1-based)
local white_of = {}
for _, im in ipairs(out.atlases.fx.images) do
  white_of[("%s/%s/%s/%d"):format(im.name, im.variant, im.dir, im.frame + 1)] = whites(im.grid)
end

local function world()
  return H.world({
    arena = H.arena_data({}, H.entities({ 12, 20 }, { 0, 0 }, { { "target", 4, 4 } })),
  })
end

-- Every event kind with an effect, once.
local function all_events()
  return {
    { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 1600, y = 2600 },
    { type = "shot", tank = 2, bullet = 3, dir = "up", x = 100, y = 3000 },
    { type = "bullet_cancel", a = 4, b = 5, x = 1000, y = 1000 },
    { type = "bullet_hit_solid", bullet = 8, kind = "solid", terrain = "steel", x = 2000, y = 600 },
    { type = "bullet_hit_solid", bullet = 9, kind = "bound", x = 2000, y = 0 },
    { type = "terrain_destroyed", terrain = "brick", bullet = 6, cells = { 100, 101 } },
    { type = "tank_hit", tank = 3, by = 1, bullet = 7, friendly = false, x = 520, y = 520 },
    { type = "tank_respawn", tank = 2, x = 2000, y = 2000 },
  }
end

-- Runs the events through fx in `mode`; returns the set of drawn
-- "sprite:frame" keys, the white pixels per drawn frame and the spawn trace.
local function drive(mode, ticks, switch)
  local w = world()
  local st = fx.new(1, { flash = mode })
  local drawn, trace, max_white = {}, {}, 0
  for t = 1, ticks do
    fx.update(st, t == 1 and all_events() or {}, w)
    if switch and switch[t] then
      fx.set_flash(st, switch[t])
    end
    for _, p in ipairs(st.pool) do
      if p.on then
        trace[#trace + 1] = ("%d:%s:%s:%d,%d"):format(t, p.sprite, p.variant, p.x, p.y)
        local f = fx.draw_frame(st, p)
        if f then
          drawn[p.sprite .. ":" .. f] = true
          local wn = white_of[("%s/%s/up/%d"):format(p.sprite, p.variant, f)] or 0
          if not NOT_FX[p.sprite] and wn > max_white then
            max_white = wn
          end
        end
      end
    end
  end
  return drawn, table.concat(trace, "|"), max_white, st
end

describe("flash control: the atlas and the frame map (T1)", function()
  it("maps every full-bright effect frame away in reduced and off", function()
    local bright = {}
    for _, im in ipairs(out.atlases.fx.images) do
      local f = im.frame + 1
      if not NOT_FX[im.name] and not im.name:match("^hitflash_") then
        if whites(im.grid) >= FULL_BRIGHT then
          bright[#bright + 1] = im.name .. ":" .. im.variant .. ":" .. f
          for _, mode in ipairs({ "reduced", "off" }) do
            local map = fx.FLASH_MAP[mode][im.name]
            local r = map and map[f]
            assert(
              r ~= nil,
              ("%s frame %d is full-bright but not mapped in %s"):format(im.name, f, mode)
            )
            if r then
              local key = ("%s/%s/%s/%d"):format(im.name, im.variant, im.dir, r)
              assert(white_of[key] < FULL_BRIGHT, key .. " (the substitute) is full-bright")
            end
          end
        end
      end
    end
    -- non-vacuous: the bright frames are the ones the art defines
    table.sort(bright)
    assert.are.same({
      "fireball:a:1",
      "fireball:a:2",
      "fireball:b:1",
      "fireball:b:2",
      "flash:classic:1",
      "flash:classic:2",
      "impact:steel:1",
      "spawn:classic:7",
    }, bright)
  end)

  it("keeps the dummy hit flash full in full, dim in reduced, absent in off", function()
    local full_n = white_of["hitflash_target/up/up/1"]
    local dim_n = white_of["hitflash_target/up/up/2"]
    assert.is_true(full_n >= FULL_BRIGHT, "frame 1 is the full flash")
    assert.is_true(dim_n < FULL_BRIGHT, "frame 2 is dim")
    for mode, want in pairs({ full = 1, reduced = 2, off = false }) do
      local st = fx.new(1, { flash = mode })
      fx.update(st, {
        { type = "tank_hit", tank = 3, by = 1, bullet = 7, friendly = false, x = 520, y = 520 },
      }, world())
      assert.are.equal(want or nil, fx.hitflash_frame(st, 3), mode)
    end
  end)
end)

describe("flash control in play (T1)", function()
  it("full shows the flashes; reduced and off never draw a full-bright frame", function()
    local d_full, _, white_full = drive("full", 60)
    assert.is_true(d_full["flash:1"] and d_full["muzzle:1"] and d_full["cancel:1"])
    assert.is_true(white_full >= FULL_BRIGHT)
    for _, mode in ipairs({ "reduced", "off" }) do
      local d, _, white = drive(mode, 60)
      assert.is_true(white < FULL_BRIGHT, mode .. ": a full-bright frame was drawn")
      assert.is_nil(d["flash:1"] or d["flash:2"])
      assert.is_nil(d["fireball:1"] or d["fireball:2"])
      assert.is_nil(d["muzzle:1"] or d["cancel:1"])
    end
  end)

  it("off removes the transient flashes and keeps the essential feedback", function()
    local d, _, _, st = drive("off", 60)
    -- no muzzle flash or cancel burst; their smoke wisp and embers stay
    assert.is_nil(d["muzzle:1"] or d["muzzle:2"] or d["cancel:1"] or d["cancel:2"])
    assert.is_true(d["muzzle:3"] and d["cancel:3"])
    -- essential feedback
    local essential = { "fireball:3", "fireball:6", "smoke:1", "shock:1", "impact:2", "spawn:1" }
    for _, k in ipairs(essential) do
      assert.is_true(d[k], k)
    end
    local chunk, dot = false, false
    for k in pairs(d) do
      chunk = chunk or k:match("^chunk:") ~= nil
      dot = dot or k:match("^dot:") ~= nil
    end
    assert.is_true(chunk and dot, "debris and sparks")
    -- no strobe: the blocked-respawn marker holds steady
    for t = 1, 40 do
      assert.are.equal(1, fx.marker_frame(st, t))
    end
    local full = fx.new(1)
    local seen = {}
    for t = 1, 40 do
      seen[fx.marker_frame(full, t)] = true
    end
    assert.is_true(seen[1] and seen[2], "full pulses")
  end)

  it("spawns the same particles in every mode (the caps hold in every mode)", function()
    local _, a = drive("full", 50)
    local _, b = drive("reduced", 50)
    local _, c = drive("off", 50)
    assert.are.equal(a, b)
    assert.are.equal(a, c)
  end)

  it("a mode change applies at once to effects that are already running", function()
    local w = world()
    local st = fx.new(1)
    fx.update(st, {
      { type = "tank_hit", tank = 1, by = 2, bullet = 1, friendly = false, x = 1600, y = 2600 },
      { type = "shot", tank = 2, bullet = 3, dir = "up", x = 100, y = 3000 },
      { type = "tank_hit", tank = 3, by = 1, bullet = 7, friendly = false, x = 520, y = 520 },
    }, w)
    local function frame_of(name)
      for _, p in ipairs(st.pool) do
        if p.on and p.sprite == name then
          return fx.draw_frame(st, p)
        end
      end
    end
    assert.are.equal(1, frame_of("flash"))
    assert.are.equal(1, frame_of("muzzle"))
    assert.are.equal(1, frame_of("fireball"))
    assert.are.equal(1, fx.hitflash_frame(st, 3))
    fx.set_flash(st, "off")
    assert.is_nil(frame_of("flash"))
    assert.is_nil(frame_of("muzzle"))
    assert.are.equal(3, frame_of("fireball"))
    assert.is_nil(fx.hitflash_frame(st, 3))
    fx.set_flash(st, "reduced")
    assert.is_nil(frame_of("flash"))
    assert.are.equal(2, frame_of("muzzle"))
    assert.are.equal(2, fx.hitflash_frame(st, 3))
    fx.set_flash(st, "full")
    assert.are.equal(1, frame_of("flash"))
    assert.has_error(function()
      fx.set_flash(st, "dim")
    end)
  end)

  it("the renderer draws no flash sprite or hit flash with flash off", function()
    local stub, restore = gfx_stub.install()
    local ok, err = pcall(function()
      local w = world()
      local p = presentation.new(w, { flash = "full" })
      local st = { world = w, pres = p }
      presentation.update(p, all_events(), w)
      local function names()
        stub.clear()
        local d = arena_view.context(st)
        d.lg.setCanvas(arena_view.world_canvas())
        for _, name in ipairs(layout.LAYERS) do
          if name == "post" then
            break
          end
          arena_view.PAINTERS[name](d)
        end
        local set = {}
        for _, dr in ipairs(stub.sprite_draws(1, "fx")) do
          set[dr.sprite.name .. ":" .. dr.sprite.frame] = true
        end
        return set
      end
      local full = names()
      assert.is_true(full["flash:1"] and full["muzzle:1"] and full["hitflash_target:1"])
      fx.set_flash(p.fx, "off")
      local off = names()
      for k in pairs(off) do
        assert.is_nil(k:match("^flash:"), k)
        assert.is_nil(k:match("^hitflash_"), k)
        assert.is_falsy(k == "muzzle:1" or k == "muzzle:2" or k == "cancel:1", k)
        assert.is_falsy(k == "fireball:1" or k == "fireball:2", k)
      end
      assert.is_true(off["fireball:3"]) -- the fireball itself stays
    end)
    restore()
    assert(ok, err)
  end)
end)

describe("flash control from the CLI and F10 (T1)", function()
  local function new_state(extra)
    local ctx = {
      arena = "g1_arena",
      read_level = levels.read_arena,
      quit = function() end,
      save_replay = function()
        return "mem"
      end,
    }
    for k, v in pairs(extra or {}) do
      ctx[k] = v
    end
    local st = arena_state.new(ctx)
    st:enter()
    return st
  end

  it("--flash accepts full, reduced and off and rejects anything else", function()
    for _, m in ipairs({ "full", "reduced", "off" }) do
      assert.are.equal(m, args.parse({ "--flash=" .. m }).flash)
    end
    assert.has_error(function()
      args.parse({ "--flash=dim" })
    end)
    local st = new_state({ flash = "off" })
    assert.are.equal("off", st.flash)
    assert.are.equal("off", st.pres.fx.flash)
  end)

  it("F10 cycles full -> reduced -> off -> full, and only the flash mode", function()
    local st = new_state()
    local level, strip = st.player_level, st.debug_strip
    assert.are.equal("full", st.flash)
    for _, want in ipairs({ "reduced", "off", "full", "reduced" }) do
      st:keypressed("f10")
      assert.are.equal(want, st.flash)
      assert.are.equal(want, st.pres.fx.flash)
    end
    assert.are.equal(level, st.player_level)
    assert.are.equal(strip, st.debug_strip)
  end)
end)
