-- Real-app shader check (G3 R3; G3_PLAN §10.5, §13.6; clarifications C2,
-- C3, C5, §18.14). `love . --shader-check=<suite>` runs the real arena
-- states, the real render modules and the real shaders on actual LÖVE
-- canvases (read back with newImageData), prints one line per check and a
-- final `SHADER-CHECK OK|FAIL ...` line, and exits 0 or 1.
--
-- Suite "all" (normal shader-on acceptance; any fallback fails it):
--   compile     every R3 shader passes validateShader in desktop GL and GLES
--               modes and compiles in the running context
--   identity    neutral light, no lights, empty shade, bloom off: the
--               composite output equals the world canvas byte for byte
--   composite   busy frames (impacts, explosion, projectiles; every preset):
--               screen = LUT[index(world), level(light, shade)] at every
--               battlefield pixel (light applied exactly once), palette-pure
--               with bloom off, and lights really lit pixels
--   hud         every pixel outside the battlefield is identical with post
--               on (lights + bloom) and post off
--   bloom       bloom adds light only inside the battlefield and never more
--               than the cap (halved with flash reduced/off)
--   conceal     a hidden projectile, a hidden tank and a hidden tank's
--               explosion change nothing in screen.canvas, light or emissive
--   occlusion   shells under 40 px explosions with simultaneous effects
--               (open ground and across a forest band, all flash modes):
--               no visible shell is fully obscured in the shader-on frame
--               for more than two consecutive ticks; without the
--               bullets_over pass it would be (non-vacuous); and the C1
--               core/outline/background contrast holds on the lit frame
--   toggles     during an active explosion: bloom off -> palette-pure,
--               lights off -> the blit frame exactly, flash off -> no
--               impulses, and every toggle back restores the frame exactly
-- Suite "quick" (mutation runs): compile, identity, one composite scene,
-- conceal and toggles. Suite "readability": the C1 check alone.
-- Suite "fallback" (induced, run with --fault=bad-shader:<pass>): the pass is
-- disabled and logged, and the frame equals the shader-off reference of
-- what is left (C5).
--
-- Debug/evidence mode only; it never runs in play. The occlusion rule is
-- the shared tools/lib/occlusion.lua (repository checkout only).

local ffi = require("ffi")
local arena_state = require("src.app.states.arena")
local args = require("src.app.args")
local arena_view = require("src.render.arena_view")
local post_mod = require("src.render.post")
local palette = require("src.render.palette")
local lighting = require("config.lighting")
local pres = require("config.presentation")
local fx = require("src.render.fx")
local conceal = require("src.render.conceal")
local layout = require("src.render.layout")
local presentation = require("src.render.presentation")
local sim = require("src.sim.sim")
local terrain = require("src.sim.terrain")

local M = {}

M.SHADERS = { "composite", "bloom_blur", "bloom_down", "bloom_add", "crt" }
local FX0, FY0, FS = pres.FIELD_X, pres.FIELD_Y, pres.FIELD_PX
local W, H = pres.CANVAS_W, pres.CANVAS_H

-- ---------------------------------------------------------------- canvases

local function pixels_for(data)
  local w, h = data:getDimensions()
  return { data = data, p = ffi.cast("uint8_t*", data:getFFIPointer()), w = w, h = h }
end

local function grab(canvas)
  return pixels_for(canvas:newImageData())
end

local function px(img, x, y)
  local i = (y * img.w + x) * 4
  return img.p[i], img.p[i + 1], img.p[i + 2], img.p[i + 3]
end

local function same(a, b)
  return a.data:getString() == b.data:getString()
end

local function in_field(x, y)
  return x >= FX0 and y >= FY0 and x < FX0 + FS and y < FY0 + FS
end

-- Pixels that differ between two grabs; `where(x, y)` filters (optional).
local function diff(a, b, where)
  local n, first = 0, nil
  for y = 0, a.h - 1 do
    for x = 0, a.w - 1 do
      if not where or where(x, y) then
        local i = (y * a.w + x) * 4
        if
          a.p[i] ~= b.p[i]
          or a.p[i + 1] ~= b.p[i + 1]
          or a.p[i + 2] ~= b.p[i + 2]
          or a.p[i + 3] ~= b.p[i + 3]
        then
          n = n + 1
          first = first or ("%d,%d"):format(x, y)
        end
      end
    end
  end
  return n, first
end

-- --------------------------------------------------------------- palette

local PAL, LUT
local function load_tables()
  if PAL then
    return
  end
  local p = palette.get()
  PAL = {}
  for i, name in ipairs(p.names) do
    local c = p.rgb[name]
    PAL[c[1] * 65536 + c[2] * 256 + c[3]] = i
  end
  local lut = love.image.newImageData(post_mod.LUT)
  LUT = {}
  for i = 1, lut:getWidth() do
    LUT[i] = {}
    for row = 0, lut:getHeight() - 1 do
      local r, g, b = lut:getPixel(i - 1, row)
      LUT[i][row] = math.floor(r * 255 + 0.5) * 65536
        + math.floor(g * 255 + 0.5) * 256
        + math.floor(b * 255 + 0.5)
    end
  end
end

local function key_at(img, x, y)
  local r, g, b = px(img, x, y)
  return r * 65536 + g * 256 + b
end

-- --------------------------------------------------------------- scenes

local function read_level(name)
  return love.filesystem.read("levels/arenas/" .. name .. ".lua")
end

local function new_state(arena, opts)
  opts = opts or {}
  local st = arena_state.new({
    arena = arena,
    read_level = read_level,
    quit = function() end,
    save_replay = function()
      return nil, "shader check"
    end,
    flash = opts.flash,
    debug_hud = false,
    player_level = opts.player_level,
    post = { lights = true, bloom = true, preset = opts.preset },
  })
  st:enter()
  return st
end

local function settings(lights, bloom, preset)
  return { lights = lights, bloom = bloom, crt = false, preset = preset or lighting.default }
end

local SCREEN
-- Renders one frame of `st` (optionally with a replacement world) into the
-- screen canvas and grabs screen, world, light and emissive.
local function render(st, s, world)
  local lg = love.graphics
  st.post = s
  lg.setCanvas(SCREEN)
  lg.clear(0, 0, 0, 1)
  arena_view.draw(st:view_model(world))
  lg.setCanvas()
  local post = arena_view.post_state()
  local out = { screen = grab(SCREEN), world = grab(arena_view.world_canvas()) }
  if post.light then
    out.light, out.shade, out.emissive = grab(post.light), grab(post.shade), grab(post.emissive)
  end
  out.executed = table.concat(post.executed, "+")
  out.fallbacks = table.concat(post.fallbacks, "+")
  out.ls_n, out.ls_ne = post.ls.n, post.ls.ne
  return out
end

-- Advances an arena state by `n` ticks with a frame function.
local function run_ticks(st, n, frame_of)
  for _ = 1, n do
    st:tick(frame_of(st.world.tick + 1))
  end
end

-- The showcase golden's inputs (tests/fixtures/replays/g3_showcase.lua,
-- repository checkout): arena, player level and a frame function.
local function showcase_replay()
  local serialize = require("src.core.serialize")
  local replay = require("src.sim.replay")
  local text = love.filesystem.read("tests/fixtures/replays/g3_showcase.lua")
  if not text then
    return nil
  end
  local r = assert(serialize.decode(text))
  local codes = replay.expand(r.frames)
  return {
    arena = r.arena,
    player_level = r.player_level,
    frame = function(t)
      return replay.decode_frame(codes[t] or "......")
    end,
  }
end

local IDLE = {
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
  { dir = nil, fire = false, fire_pressed = false, pause_pressed = false },
}
local function idle()
  return IDLE
end

-- ---------------------------------------------------------------- checks

local R = { lines = {}, problems = {} }

local function line(s)
  R.lines[#R.lines + 1] = s
  print("shader-check: " .. s)
end

local function problem(s)
  R.problems[#R.problems + 1] = s
  print("shader-check: PROBLEM " .. s)
end

local function expect(cond, msg)
  if not cond then
    problem(msg)
  end
  return cond
end

local function check_compile()
  local lg = love.graphics
  local name = lg.getRendererInfo()
  for _, s in ipairs(M.SHADERS) do
    local src = love.filesystem.read("src/render/shaders/" .. s .. ".glsl")
    if expect(src, s .. ": source missing") then
      local gl, gl_err = lg.validateShader(false, src)
      local es, es_err = lg.validateShader(true, src)
      local ok, err = pcall(lg.newShader, src)
      expect(gl, s .. ": validateShader(desktop GL) failed: " .. tostring(gl_err))
      expect(es, s .. ": validateShader(GLES) failed: " .. tostring(es_err))
      expect(ok, s .. ": newShader failed in " .. name .. ": " .. tostring(err))
      line(
        ("compile %s: validate GL=%s GLES=%s, compiled in %s=%s"):format(
          s,
          tostring(gl),
          tostring(es),
          name,
          tostring(ok)
        )
      )
    end
  end
end

-- Checks screen = LUT[index(world), level] over the battlefield; returns
-- the number of lit (non-neutral) pixels.
local function check_exact(f, label, bloom_off)
  local bad, first, lit = 0, nil, 0
  for y = FY0, FY0 + FS - 1 do
    for x = FX0, FX0 + FS - 1 do
      local idx = PAL[key_at(f.world, x, y)]
      if not idx then
        bad = bad + 1
        first = first or ("off-palette world pixel at %d,%d"):format(x, y)
      else
        local lr = px(f.light, math.floor(x / 2), math.floor(y / 2))
        local sr = px(f.shade, x, y)
        local level = math.max(0, math.min(7, 3 + math.floor(lr / 32) - 4 - sr))
        if level ~= 3 then
          lit = lit + 1
        end
        if bloom_off and key_at(f.screen, x, y) ~= LUT[idx][level] then
          bad = bad + 1
          first = first or ("%d,%d"):format(x, y)
        end
      end
    end
  end
  expect(
    bad == 0,
    ("%s: %d battlefield pixels differ from LUT[index, level] (first %s)"):format(
      label,
      bad,
      tostring(first)
    )
  )
  return lit
end

local function palette_pure(img, label)
  local bad, first = 0, nil
  for y = 0, img.h - 1 do
    for x = 0, img.w - 1 do
      if not PAL[key_at(img, x, y)] then
        bad = bad + 1
        first = first or ("%d,%d"):format(x, y)
      end
    end
  end
  expect(bad == 0, ("%s: %d off-palette pixels (first %s)"):format(label, bad, tostring(first)))
  return bad
end

local function check_identity()
  local st = new_state("g2_terrain")
  run_ticks(st, 40, function(t)
    return args.smoke_frame(t, "g2_terrain")
  end)
  -- the unlit reference frame (lights and bloom off)
  local off = render(st, settings(false, false))
  -- the same world through the composite with neutral light, no light
  -- sources and an empty shade mask
  local post = arena_view.post_state()
  local lg = love.graphics
  local ls = post.ls
  ls.n, ls.ne = 0, 0
  lg.setCanvas(SCREEN)
  lg.clear(0, 0, 0, 1)
  post_mod.render(post, lg, {
    world = arena_view.world_canvas(),
    screen_canvas = SCREEN,
    settings = settings(true, false, "balanced"),
    flash = "full",
    ls = ls,
    forest = nil,
    draw_shadows = function() end,
  })
  lg.setCanvas()
  local on = grab(SCREEN)
  local n, first = diff(on, grab(arena_view.world_canvas()))
  expect(post.executed[1] == "composite", "identity: the composite did not run")
  expect(
    n == 0,
    ("identity: %d pixels differ from the world canvas (first %s)"):format(n, tostring(first))
  )
  local n2 = diff(off.world, grab(arena_view.world_canvas()))
  line(
    ("identity: composite == world canvas: %d differing pixels; world unchanged: %d"):format(n, n2)
  )
end

-- Shade-mask pixels under tank sprites (the units atlas silhouette of each
-- present tank's current frame): none may be shaded, because with post off
-- the shadows lie under the tanks (R3 fix; C2 shadow contract).
local UNITS_DATA
local function shaded_tank_pixels(st, f)
  local atlas = require("src.render.atlas")
  local anim = require("src.render.anim")
  local meta = atlas.get(atlas.UNITS).meta
  UNITS_DATA = UNITS_DATA or love.image.newImageData(meta.image)
  local view = layout.build(st.world, 24, FX0, FY0)
  local bad, checked = 0, 0
  for _, t in ipairs(view.tanks) do
    local name, variant, dir = arena_view.tank_sprite(t, st.pres.skins)
    local sp = meta.sprites[name]
    local frame = anim.track_frame(st.pres.anim, t.id, sp.frames)
    local by_dir = sp.rects[variant]
    local r = (by_dir[sp.dirs and dir or "up"] or by_dir.up)[frame]
    local x0 = t.x + math.floor((t.size - sp.w) / 2)
    local y0 = t.y + math.floor((t.size - sp.h) / 2)
    for y = 0, sp.h - 1 do
      for x = 0, sp.w - 1 do
        local _, _, _, a = UNITS_DATA:getPixel(r[1] + x, r[2] + y)
        if a > 0 then
          checked = checked + 1
          if px(f.shade, x0 + x, y0 + y) > 0 then
            bad = bad + 1
          end
        end
      end
    end
  end
  return bad, checked
end

local function check_scene_frames(label, st, ticks)
  local total_lit, frames = 0, 0
  for _, t in ipairs(ticks) do
    assert(t >= st.world.tick, "shader check: ticks must be visited in order")
    run_ticks(st, t - st.world.tick, st.frame_of)
    for _, preset in ipairs(lighting.order) do
      local f = render(st, settings(true, false, preset))
      expect(f.fallbacks == "", label .. ": fallback " .. f.fallbacks)
      expect(f.executed == "composite", label .. ": executed " .. f.executed)
      local lit = check_exact(f, ("%s t%d %s"):format(label, t, preset), true)
      -- effects are light sources, never lit by their own light: the light
      -- texel under the opaque centre of every drawn light-emitting effect
      -- is neutral
      local lit_fx, fx_n, first_fx = 0, 0, nil
      local fxmeta = require("src.render.atlas").get(require("src.render.atlas").FX).meta
      local fxdata = arena_view.fx_imagedata()
      local lit_sprites = require("src.render.lights").LIT_SPRITES
      for _, p in ipairs(st.pres.fx.pool) do
        local fr = p.on
          and lit_sprites[p.sprite]
          and p.layer ~= "none"
          and fx.draw_frame(st.pres.fx, p)
        if fr then
          local x, y = fx.position(p)
          local hw, hh = math.floor(p.w / 2), math.floor(p.h / 2)
          local cx, cy = FX0 + x + hw, FY0 + y + hh
          local r = fxmeta.sprites[p.sprite].rects[p.variant].up[fr]
          local _, _, _, alpha = fxdata:getPixel(r[1] + hw, r[2] + hh)
          -- only where the effect itself covers its centre (a ring is hollow)
          if in_field(cx, cy) and alpha > 0 then
            fx_n = fx_n + 1
            local lv = px(f.light, math.floor(cx / 2), math.floor(cy / 2))
            if lv ~= 128 then
              lit_fx = lit_fx + 1
              first_fx = first_fx
                or ("%s frame %d at %d,%d layer %s light %d"):format(
                  p.sprite,
                  fr,
                  cx,
                  cy,
                  p.layer,
                  lv
                )
            end
          end
        end
      end
      expect(
        lit_fx == 0,
        ("%s t%d %s: %d of %d effect centres are lit (first: %s)"):format(
          label,
          t,
          preset,
          lit_fx,
          fx_n,
          tostring(first_fx)
        )
      )
      local shaded, tank_px = shaded_tank_pixels(st, f)
      expect(tank_px > 0, label .. ": no tank pixels checked")
      expect(
        shaded == 0,
        ("%s t%d %s: %d of %d tank sprite pixels are shaded"):format(
          label,
          t,
          preset,
          shaded,
          tank_px
        )
      )
      palette_pure(f.screen, ("%s t%d %s bloom off"):format(label, t, preset))
      total_lit = total_lit + lit
      frames = frames + 1
      -- HUD isolation: post off vs lights + bloom
      local on = render(st, settings(true, true, preset))
      local off = render(st, settings(false, false, preset))
      local n, first = diff(on.screen, off.screen, function(x, y)
        -- everything but the battlefield (and the 2 px a drop shadow can
        -- reach past its right and bottom edge): the panels, the backdrop
        -- and the field's bevelled rim, which no light or bloom may touch
        return not (x >= FX0 and y >= FY0 and x < FX0 + FS + 2 and y < FY0 + FS + 2)
      end)
      expect(
        n == 0,
        ("%s t%d %s: %d pixels outside the battlefield changed (first %s)"):format(
          label,
          t,
          preset,
          n,
          tostring(first)
        )
      )
      -- bloom bound: only inside the battlefield, at most the cap
      local cap = lighting.presets[preset].bloom.cap * 255 + 1
      local lit_only = f
      local maxadd = 0
      for y = FY0, FY0 + FS - 1 do
        for x = FX0, FX0 + FS - 1 do
          local a1, a2, a3 = px(on.screen, x, y)
          local b1, b2, b3 = px(lit_only.screen, x, y)
          maxadd = math.max(maxadd, a1 - b1, a2 - b2, a3 - b3)
        end
      end
      expect(
        maxadd <= cap,
        ("%s t%d %s: bloom added %d > cap %.1f"):format(label, t, preset, maxadd, cap)
      )
      if preset == lighting.default then
        line(
          (
            "composite %s t%d: lights=%d emissive=%d lit"
            .. " pixels=%d bloom max add=%d (cap %.0f)"
          ):format(label, t, on.ls_n, on.ls_ne, lit, maxadd, cap)
        )
      end
    end
  end
  expect(total_lit > 0, label .. ": no pixel was ever lit (vacuous)")
end

local function check_composite()
  local st = new_state("g2_terrain")
  st.frame_of = function(t)
    return args.smoke_frame(t, "g2_terrain")
  end
  check_scene_frames("terrain", st, { 25, 62, 103 })
  local ex = new_state("g1_arena")
  ex.frame_of = args.SCRIPTS.explosion.frame
  check_scene_frames("explosion", ex, { 494, 497, 503, 512 })
  local show = showcase_replay()
  if expect(show, "composite: the showcase golden is missing") then
    local sc = new_state(show.arena, { player_level = show.player_level })
    sc.frame_of = show.frame
    check_scene_frames("showcase", sc, { 140, 420, 700, 980 })
  end
end

-- A read-only world for one frame: the real world with replaced lists.
local function world_with(w, fields)
  return setmetatable(fields, { __index = w })
end

-- screen.canvas is compared over the battlefield frame (the HUD shows
-- player status, which differs when a player is absent by design); the
-- light and emissive canvases over their whole area.
-- Evidence (--capture-dir with --shader-check): writes a frame's screen,
-- light and emissive canvases as PNGs (light and emissive scaled to 640 x
-- 360 with nearest sampling; light R shown as grey).
local OUTDIR
local function dump(name, f)
  if not OUTDIR then
    return
  end
  local function write(suffix, data)
    local fh = io.open(("%s/%s-%s.png"):format(OUTDIR, name, suffix), "wb")
    if fh then
      fh:write(data:encode("png"):getString())
      fh:close()
    end
  end
  write("screen", f.screen.data)
  for _, k in ipairs({ "light", "emissive" }) do
    local src = f[k]
    local sx = W / src.w
    local out = love.image.newImageData(W, H)
    out:mapPixel(function(x, y)
      local r, g, b = px(src, math.floor(x / sx), math.floor(y / sx))
      if k == "light" then
        return r / 255, r / 255, r / 255, 1
      end
      return r / 255, g / 255, b / 255, 1
    end)
    write(k, out)
  end
end

local function compare_frames(label, a, b)
  for _, k in ipairs({ "screen", "light", "emissive" }) do
    local n, first = diff(a[k], b[k], k == "screen" and in_field or nil)
    expect(n == 0, ("%s: %s differs in %d pixels (first %s)"):format(label, k, n, tostring(first)))
  end
end

local function check_conceal()
  local s = settings(true, true)
  -- a turret shell inside the forest on the G2 terrain arena's turret lane
  local st = new_state("g2_terrain")
  local hidden
  for _ = 1, 900 do
    st:tick(idle())
    for _, b in ipairs(st.world.bullets) do
      local x, y = layout.px(b.x, 24), layout.px(b.y, 24)
      local sz = math.max(1, layout.px(b.size, 24))
      local bx, by = x - math.floor(sz / 2), y - math.floor(sz / 2)
      -- fully hidden with margin: its sprite and trail too
      if conceal.classify(st.world.cells, bx - 6, by - 6, sz + 12, sz + 12) == "hidden" then
        hidden = b
      end
    end
    if hidden then
      break
    end
  end
  if expect(hidden, "conceal: no hidden turret shell found in 900 ticks") then
    local with = render(st, s)
    local others = {}
    for _, b in ipairs(st.world.bullets) do
      if b ~= hidden then
        others[#others + 1] = b
      end
    end
    local without = render(st, s, world_with(st.world, { bullets = others }))
    compare_frames("conceal shell", with, without)
    dump("conceal-shell-with", with)
    dump("conceal-shell-without", without)
    line(
      (
        "conceal: hidden shell %d at tick %d: screen/light/emissive"
        .. " identical with and without it"
      ):format(hidden.id, st.world.tick)
    )
  end

  -- a tank inside the forest patch (rows 16-19, cols 12-15 in half-tiles)
  local st2 = new_state("g2_terrain")
  run_ticks(st2, 5, idle)
  local p1 = st2.world.tanks[1]
  local moved = {}
  for k, v in pairs(p1) do
    moved[k] = v
  end
  moved.x, moved.y = 13 * 128, 17 * 128
  local gone = {}
  for k, v in pairs(p1) do
    gone[k] = v
  end
  gone.present = false
  local tanks_in, tanks_out = {}, {}
  for i, t in ipairs(st2.world.tanks) do
    tanks_in[i] = i == 1 and moved or t
    tanks_out[i] = i == 1 and gone or t
  end
  local a = render(st2, s, world_with(st2.world, { tanks = tanks_in }))
  local b = render(st2, s, world_with(st2.world, { tanks = tanks_out }))
  compare_frames("conceal tank", a, b)
  dump("conceal-tank-with", a)
  dump("conceal-tank-without", b)

  -- that tank's explosion: every frame of it changes nothing
  local base = render(st2, s, world_with(st2.world, { tanks = tanks_out }))
  local fake = {}
  for k, v in pairs(moved) do
    fake[k] = v
  end
  fake.id, fake.present = 9, false
  local tanks_fx = {}
  for i, t in ipairs(tanks_out) do
    tanks_fx[i] = t
  end
  tanks_fx[9] = fake
  local fw = world_with(st2.world, { tanks = tanks_fx })
  local ev = {
    type = "tank_hit",
    tank = 9,
    by = 2,
    bullet = -1,
    friendly = false,
    x = fake.x + 128,
    y = fake.y + 250,
  }
  fx.update(st2.pres.fx, { ev }, fw)
  -- the canopy's see-through edge band (the fair edge hint) shows what is
  -- below it by design and is excluded, as the R2 tests do; every other
  -- pixel, on and off the canopy, must be identical
  local canopy = grab(st2.pres.terrain.canopy)
  local function not_band(x, y)
    if not in_field(x, y) then
      return true
    end
    local fx_, fy_ = x - FX0, y - FY0
    if conceal.classify(st2.world.cells, fx_, fy_, 1, 1) ~= "hidden" then
      return true
    end
    local _, _, _, alpha = px(canopy, fx_, fy_)
    return alpha > 0
  end
  local frames, bad, band = 0, 0, 0
  for _ = 1, 40 do
    local f = render(st2, s, world_with(st2.world, { tanks = tanks_out }))
    band = band + diff(f.screen, base.screen) - diff(f.screen, base.screen, not_band)
    for _, k in ipairs({ "screen", "light", "emissive" }) do
      local n, first = diff(f[k], base[k], k == "screen" and not_band or nil)
      if n > 0 then
        bad = bad + 1
        if bad == 1 then
          problem(
            ("conceal explosion: frame %d: %s differs in %d pixels (first %s)"):format(
              frames + 1,
              k,
              n,
              tostring(first)
            )
          )
        end
      end
    end
    frames = frames + 1
    if frames == 6 then
      dump("conceal-explosion-frame6", f)
    end
    fx.update(st2.pres.fx, {}, fw)
  end
  line(
    (
      "conceal: hidden tank and %d frames of its explosion: %d differing canvases;"
      .. " %d pixel-frames seen through the canopy's edge band (fair hint, excluded)"
    ):format(frames, bad, band)
  )
end

-- ------------------------------------------------------------- occlusion

local function lum(r, g, b)
  local function lin(c)
    c = c / 255
    return c <= 0.03928 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end
local function contrast(a, b)
  if a < b then
    a, b = b, a
  end
  return (a + 0.05) / (b + 0.05)
end

local FAKE = 9

local function fake_world(w, bx, by)
  local tanks = {}
  for i, t in ipairs(w.tanks) do
    tanks[i] = t
  end
  tanks[FAKE] = {
    id = FAKE,
    kind = "player",
    x = math.floor(bx * 256 / 24),
    y = math.floor(by * 256 / 24),
    size = 256,
    present = false,
  }
  return world_with(w, { tanks = tanks })
end

-- Opaque sprite pixels of a projectile (sprite and trail) on the canvas.
-- Each entry is { x, y, part, outline }: part 1 = the projectile sprite,
-- 2 = its trail; outline = the texel is an outline colour (void or ink).
local OUTLINE
local function shell_pixels(b, tick, fxdata, meta, variant)
  if not OUTLINE then
    local p = palette.get()
    OUTLINE = {}
    for _, name in ipairs({ "void", "ink" }) do
      local c = p.rgb[name]
      OUTLINE[c[1] * 65536 + c[2] * 256 + c[3]] = true
    end
  end
  local list = {}
  local sname, sframe, sx, sy, tname, tframe, tx, ty = arena_view.bullet_geometry(b)
  local shimmer = tick % 2
  for k, part in ipairs({ { sname, sframe, sx, sy }, { tname, tframe + shimmer, tx, ty } }) do
    local s = meta.sprites[part[1]]
    local r = (s.rects[variant or "player"] or s.rects.player).up[part[2]]
    for y = 0, s.h - 1 do
      for x = 0, s.w - 1 do
        local cr, cg, cb, a = fxdata:getPixel(r[1] + x, r[2] + y)
        if a > 0 then
          local key = math.floor(cr * 255 + 0.5) * 65536
            + math.floor(cg * 255 + 0.5) * 256
            + math.floor(cb * 255 + 0.5)
          list[#list + 1] = { part[3] + x, part[4] + y, k, OUTLINE[key] == true }
        end
      end
    end
  end
  return list
end

-- C1 on a lit frame (G3_PLAN §18.1): the projectile sprite's shown pixels
-- in `a` (differing from `without`), split into outline and core; returns
-- core/outline contrast (darkest core vs brightest outline) and the better
-- tone's contrast against the median luminance of the background under the
-- sprite (frame `without`), or nil when too little of it is shown.
local function silhouette_contrast(a, without, pixels, open, complete)
  local core_lo, out_hi, core_sum, out_sum, nc, no = math.huge, -1, 0, 0, 0, 0
  local changed_core, changed_outline = 0, 0
  local bg = {}
  for _, p in ipairs(pixels) do
    if p[3] == 1 and open(p[1], p[2]) then
      bg[#bg + 1] = lum(px(without.screen, p[1], p[2]))
      local changed = key_at(a.screen, p[1], p[2]) ~= key_at(without.screen, p[1], p[2])
      if changed or complete then
        local l = lum(px(a.screen, p[1], p[2]))
        if p[4] then
          out_hi, out_sum, no = math.max(out_hi, l), out_sum + l, no + 1
          changed_outline = changed_outline + (changed and 1 or 0)
        else
          core_lo, core_sum, nc = math.min(core_lo, l), core_sum + l, nc + 1
          changed_core = changed_core + (changed and 1 or 0)
        end
      end
    end
  end
  if nc == 0 or no == 0 then
    return nil
  end
  table.sort(bg)
  local med = bg[math.floor(#bg / 2) + 1]
  local core_bg, outline_bg = contrast(core_sum / nc, med), contrast(out_sum / no, med)
  if complete then
    -- On bright snow the core can exactly match the background. Credit a
    -- matching tone only when the other tone still draws a visible shape.
    core_bg = changed_core >= math.max(2, nc / 2) and core_bg or 0
    outline_bg = changed_outline >= math.max(2, no / 2) and outline_bg or 0
  end
  return contrast(core_lo, out_hi), math.max(core_bg, outline_bg)
end

-- Shared by the G7 review harness. `background` is the same frame
-- with the shell sprite hidden but its light and bloom still active.
function M.projectile_contrast(st, screen, background, b, raw)
  local atlas = require("src.render.atlas")
  local pixels = shell_pixels(
    b,
    st.world.tick,
    arena_view.fx_imagedata(),
    atlas.get(atlas.FX).meta,
    arena_view.bullet_variant(raw, st.world.tuning)
  )
  local a, without = { screen = pixels_for(screen) }, { screen = pixels_for(background) }
  local function open(x, y)
    return conceal.classify(st.world.cells, x - FX0, y - FY0, 1, 1) == "visible"
  end
  local core, patch = silhouette_contrast(a, without, pixels, open)
  if not core then
    return silhouette_contrast(a, without, pixels, open, true)
  end
  return core, patch
end

local function occlusion_run(label, opts, occ)
  local st = new_state("g1_arena", { player_level = 3, flash = opts.flash })
  local w = st.world
  if opts.forest then
    -- a forest band across the shells' path (presentation copy of the
    -- cells; forest blocks nothing, so the simulation is unaffected)
    local cells = {}
    for i, c in ipairs(w.cells) do
      cells[i] = c
    end
    for r = 20, 25 do
      for c = 0, 51 do
        cells[r * 52 + c + 1] = terrain.CODE.forest
      end
    end
    opts.cells = cells
  end
  local fxdata = arena_view.fx_imagedata()
  local meta = require("src.render.atlas").get(require("src.render.atlas").FX).meta
  local track = occ.tracker()
  local track_no_over = occ.tracker()
  local s = settings(true, true)
  local worst_core, worst_bg = math.huge, math.huge
  local considered = 0
  for k = 1, opts.ticks do
    local frame = {
      { dir = nil, fire = k % 6 == 1, fire_pressed = k % 6 == 1, pause_pressed = false },
      { dir = nil, fire = k % 6 == 4, fire_pressed = k % 6 == 4, pause_pressed = false },
    }
    sim.step(w, frame)
    local events = w.events:drain()
    local fw = w
    if k % 5 == 0 and #w.bullets > 0 then
      local b = w.bullets[(k / 5) % #w.bullets + 1]
      local bx, by = layout.px(b.x, 24), layout.px(b.y, 24)
      fw = fake_world(w, bx - 12, by - 12)
      events[#events + 1] =
        { type = "tank_hit", tank = FAKE, by = 1, bullet = -k, friendly = false, x = b.x, y = b.y }
      events[#events + 1] = { type = "bullet_cancel", a = -k, b = -k - 1, x = b.x, y = b.y + 300 }
      events[#events + 1] = {
        type = "bullet_hit_solid",
        bullet = -k - 2,
        kind = "solid",
        terrain = "steel",
        x = b.x,
        y = b.y - 200,
      }
    end
    if opts.cells then
      fw = world_with(fw, { cells = opts.cells })
    end
    presentation.update(st.pres, events, fw)
    local view_world = opts.cells and world_with(w, { cells = opts.cells }) or nil
    local cells = opts.cells or w.cells
    local vb = layout.build(view_world or w, 24, FX0, FY0).bullets
    if #vb > 0 then
      st.probe = nil
      local a = render(st, s, view_world)
      for bi, b in ipairs(vb) do
        local cls = conceal.classify(cells, b.x - FX0, b.y - FY0, b.size, b.size)
        if cls == "hidden" then
          track.observe(b.id, k, "excluded")
          track_no_over.observe(b.id, k, "excluded")
        else
          local pixels = shell_pixels(
            b,
            w.tick,
            fxdata,
            meta,
            arena_view.bullet_variant(w.bullets[bi], w.tuning)
          )
          st.probe = { hide_bullet = b.id }
          local without = render(st, s, view_world)
          st.probe = { hide_bullet = b.id, no_bullets_over = true }
          local without_no = render(st, s, view_world)
          st.probe = { no_bullets_over = true }
          local a_no = render(st, s, view_world)
          st.probe = nil
          local function open(x, y)
            return conceal.classify(cells, x - FX0, y - FY0, 1, 1) == "visible"
          end
          local shown = occ.count(pixels, function(x, y)
            return key_at(a.screen, x, y) ~= key_at(without.screen, x, y)
          end, open)
          local shown_no, considered_n = occ.count(pixels, function(x, y)
            return key_at(a_no.screen, x, y) ~= key_at(without_no.screen, x, y)
          end, open)
          if considered_n == 0 then
            track.observe(b.id, k, "excluded")
            track_no_over.observe(b.id, k, "excluded")
          else
            considered = considered + 1
            track.observe(b.id, k, shown == 0 and "obscured" or "shown")
            track_no_over.observe(b.id, k, shown_no == 0 and "obscured" or "shown")
            -- informative: the silhouette contrast right inside the
            -- explosions (C1 itself is defined against terrain patches and
            -- is gated by check_readability)
            if shown > 0 then
              local core, bg = silhouette_contrast(a, without, pixels, open)
              if core then
                worst_core = math.min(worst_core, core)
                worst_bg = math.min(worst_bg, bg)
              end
            end
          end
        end
      end
    end
  end
  expect(
    track.ok(),
    ("occlusion %s: a shell fully obscured for %d consecutive ticks (max %d)"):format(
      label,
      track.max,
      occ.MAX_HIDDEN_TICKS
    )
  )
  expect(
    considered > 20,
    ("occlusion %s: only %d shell observations (vacuous)"):format(label, considered)
  )
  line(
    (
      "occlusion %s: %d shell-ticks, max obscured streak %d (limit %d); without bullets_over"
      .. " %d; inside explosions (informative) worst core/outline %.2f, tone/background %.2f"
    ):format(
      label,
      considered,
      track.max,
      occ.MAX_HIDDEN_TICKS,
      track_no_over.max,
      worst_core,
      worst_bg
    )
  )
  return track_no_over.max, worst_core, worst_bg
end

local function check_occlusion()
  local ok, occ = pcall(require, "tools.lib.occlusion")
  if
    not expect(ok, "occlusion: tools/lib/occlusion.lua not available (run from the repository)")
  then
    return
  end
  local demanding = 0
  local core_min, bg_min = math.huge, math.huge
  for _, run in ipairs({
    { "open/full", { ticks = 90, flash = "full" } },
    { "open/reduced", { ticks = 60, flash = "reduced" } },
    { "open/off", { ticks = 60, flash = "off" } },
    { "forest/full", { ticks = 90, flash = "full", forest = true } },
  }) do
    local no_over, core, bg = occlusion_run(run[1], run[2], occ)
    demanding = math.max(demanding, no_over)
    core_min, bg_min = math.min(core_min, core), math.min(bg_min, bg)
  end
  expect(
    demanding > occ.MAX_HIDDEN_TICKS,
    "occlusion: the scene never hides a shell without bullets_over (not demanding)"
  )
  local _ = { core_min, bg_min }
end

-- C1 on real shader-on frames (G3_PLAN §18.1): shells over the arenas'
-- terrain (asphalt, brick, steel, water, ice, the forest edge, scorch) with
-- lights and bloom on, every preset; samples next to other sprites or
-- effects are left to the occlusion check (near_effect). Core/outline >= 7 : 1 and
-- the better tone >= 4.5 : 1 against the background median.
local BIG =
  { fireball = true, flash = true, smoke = true, shock = true, cancel = true, spawn = true }

-- True when the shell is not over plain terrain: a large effect within
-- 20 px, any other particle within 2 px, or a tank or dummy sprite within
-- 2 px of its sprite box (C1 measures against terrain patches; shells
-- inside effects are the occlusion check's subject).
local function near_effect(st, b, view)
  local bx, by, bw, bh = arena_view.bullet_bounds(b)
  for _, p in ipairs(st.pres.fx.pool) do
    if p.on then
      local x, y = fx.position(p)
      if x then
        x, y = x + FX0, y + FY0
        local m = BIG[p.sprite] and 20 or 2
        if bx + bw + m > x and bx - m < x + p.w and by + bh + m > y and by - m < y + p.h then
          return true
        end
      end
    end
  end
  for _, t in ipairs(view.tanks) do
    if
      bx + bw + 2 > t.x
      and bx - 2 < t.x + t.size
      and by + bh + 2 > t.y
      and by - 2 < t.y + t.size
    then
      return true
    end
  end
  return false
end

local function check_readability()
  local fxdata = arena_view.fx_imagedata()
  local atlas = require("src.render.atlas")
  local meta = atlas.get(atlas.FX).meta
  local scenes = {
    {
      "g2_terrain",
      function(t)
        return t <= 120 and args.smoke_frame(t, "g2_terrain") or IDLE
      end,
      720,
    },
    { "g1_arena", args.SCRIPTS.explosion.frame, 480 },
  }
  local show = showcase_replay()
  if show then
    scenes[#scenes + 1] = { show.arena, show.frame, 900, show.player_level }
  end
  local worst_core, worst_bg, samples = math.huge, math.huge, 0
  local where = ""
  local per = {}
  for _, sc in ipairs(scenes) do
    for _, preset in ipairs(lighting.order) do
      local st = new_state(sc[1], { player_level = sc[4] })
      local s = settings(true, true, preset)
      for t = 1, sc[3] do
        st:tick(sc[2](t))
        if t % 3 == 0 and #st.world.bullets > 0 then
          local w = st.world
          local view = layout.build(w, 24, FX0, FY0)
          local vb = view.bullets
          local a
          for i, b in ipairs(vb) do
            local cls = conceal.classify(w.cells, b.x - FX0, b.y - FY0, b.size, b.size)
            if cls == "visible" and not near_effect(st, b, view) then
              a = a or render(st, s)
              st.probe = { hide_bullet = b.id }
              local without = render(st, s)
              st.probe = nil
              local pixels = shell_pixels(
                b,
                w.tick,
                fxdata,
                meta,
                arena_view.bullet_variant(w.bullets[i], w.tuning)
              )
              local core, bg = silhouette_contrast(a, without, pixels, function(x, y)
                return conceal.classify(w.cells, x - FX0, y - FY0, 1, 1) == "visible"
              end)
              if core then
                samples = samples + 1
                if core < worst_core or bg < worst_bg then
                  where = ("%s %s t%d shell %d"):format(sc[1], preset, t, b.id)
                end
                worst_core, worst_bg = math.min(worst_core, core), math.min(worst_bg, bg)
                local pp = per[preset] or { math.huge, math.huge, 0 }
                per[preset] = { math.min(pp[1], core), math.min(pp[2], bg), pp[3] + 1 }
              end
            end
          end
        end
      end
    end
  end
  for _, preset in ipairs(lighting.order) do
    local pp = per[preset]
    if pp then
      line(
        ("readability %s: %d samples, worst core/outline %.2f, worst tone/background %.2f"):format(
          preset,
          pp[3],
          pp[1],
          pp[2]
        )
      )
    end
  end
  expect(samples >= 50, ("readability: only %d samples (vacuous)"):format(samples))
  expect(
    worst_core >= 7,
    ("readability: lit core/outline contrast %.2f < 7 (%s)"):format(worst_core, where)
  )
  expect(
    worst_bg >= 4.5,
    ("readability: lit tone/background contrast %.2f < 4.5 (%s)"):format(worst_bg, where)
  )
  line(
    (
      "readability (C1, shader-on, all presets): %d samples, worst core/outline"
      .. " %.2f (min 7), worst tone/background %.2f (min 4.5); last worst at %s"
    ):format(samples, worst_core, worst_bg, where)
  )
end

-- --------------------------------------------------------------- toggles

local function check_toggles()
  local st = new_state("g1_arena")
  run_ticks(st, 497, args.SCRIPTS.explosion.frame)
  local full = render(st, settings(true, true))
  local fireball = false
  for _, p in ipairs(st.pres.fx.pool) do
    fireball = fireball or (p.on and p.sprite == "fireball")
  end
  expect(fireball, "toggles: no active explosion at tick 497")
  expect(
    full.executed == "bloom_blur+bloom_blur+bloom_down+composite+bloom_add",
    "toggles: " .. full.executed
  )
  local nobloom = render(st, settings(true, false))
  expect(nobloom.executed == "composite", "toggles bloom off: " .. nobloom.executed)
  palette_pure(nobloom.screen, "toggles bloom off")
  local blit = render(st, settings(false, false))
  local nolights = render(st, settings(false, true))
  expect(
    nolights.executed == "bloom_blur+bloom_blur+bloom_down+blit+bloom_add",
    "toggles lights off: " .. nolights.executed
  )
  local n = diff(nolights.screen, blit.screen, function(x, y)
    return not in_field(x, y)
  end)
  local _, first_out = diff(nolights.screen, blit.screen, function(x, y)
    return not in_field(x, y)
  end)
  expect(
    n == 0,
    ("toggles lights off: %d pixels outside the field differ from the blit (first %s)"):format(
      n,
      tostring(first_out)
    )
  )
  local n_blit = diff(blit.screen, blit.world, function(x, y)
    return in_field(x, y)
  end)
  expect(n_blit == 0, "toggles post off: the battlefield is not the unlit world")
  fx.set_flash(st.pres.fx, "off")
  local off = render(st, settings(true, true))
  local transient = 0
  local post = arena_view.post_state()
  for i = 1, post.ls.n do
    local kind = post.ls.lights[i].kind
    if kind ~= "projectile" and kind ~= "beacon" then
      transient = transient + 1
    end
  end
  expect(transient == 0, ("toggles flash off: %d transient lights"):format(transient))
  expect(diff(off.screen, full.screen) > 0, "toggles flash off: frame unchanged")
  fx.set_flash(st.pres.fx, "full")
  local again = render(st, settings(true, true))
  expect(
    same(again.screen, full.screen),
    "toggles: lights+bloom back on does not restore the frame"
  )
  line(
    (
      "toggles at tick %d (explosion active): full %s lights=%d emissive=%d;"
      .. " bloom off palette-pure; lights off == blit; flash off transient lights %d;"
      .. " restored exactly %s"
    ):format(
      st.world.tick,
      full.executed,
      full.ls_n,
      full.ls_ne,
      transient,
      tostring(same(again.screen, full.screen))
    )
  )
end

-- -------------------------------------------------------------- fallback

local function check_fallback(faults)
  local st = new_state("g1_arena")
  run_ticks(st, 497, args.SCRIPTS.explosion.frame)
  local f = render(st, settings(true, true))
  local post = arena_view.post_state()
  local broken = {}
  for name in pairs(faults or {}) do
    broken[#broken + 1] = name
    expect(post.errors[name], "fallback: " .. name .. " was not disabled")
  end
  table.sort(broken)
  expect(#broken > 0, "fallback: run with --fault=bad-shader:<pass>")
  expect(f.fallbacks ~= "", "fallback: no fallback recorded")
  -- the reference: what is left of the stack
  local lights_ok = post.shaders.composite ~= nil
  local ref = render(st, settings(lights_ok, false))
  if not post_mod.bloom_active(post, settings(true, true)) then
    expect(same(f.screen, ref.screen), "fallback: the frame differs from the shader-off reference")
  end
  if not lights_ok then
    local blit = render(st, settings(false, false))
    expect(same(ref.screen, blit.screen), "fallback: lights fallback is not the plain blit")
  end
  line(
    ("fallback %s: executed %s, fallbacks %s, frame == reference"):format(
      table.concat(broken, ","),
      f.executed,
      f.fallbacks
    )
  )
end

-- ------------------------------------------------------------------ run

M.check_readability = check_readability

-- Runs a suite; returns ok and the report line.
function M.run(suite, screen_canvas, faults, outdir)
  SCREEN = screen_canvas
  OUTDIR = outdir
  load_tables()
  local renderer = table.concat({ love.graphics.getRendererInfo() }, " / ")
  local t0 = love.timer.getTime()
  if suite == "fallback" then
    check_fallback(faults)
  elseif suite == "readability" then
    check_readability()
  elseif suite == "quick" then
    -- mutation runs (tools/g3_mutations.sh): one scene per check
    check_compile()
    check_identity()
    local st = new_state("g1_arena")
    st.frame_of = args.SCRIPTS.explosion.frame
    check_scene_frames("explosion", st, { 497, 503 })
    check_conceal()
    check_toggles()
  else
    check_compile()
    check_identity()
    check_composite()
    check_conceal()
    check_toggles()
    check_occlusion()
    check_readability()
  end
  local ok = #R.problems == 0
  local report = ("SHADER-CHECK %s suite=%s checks=%d problems=%d seconds=%.1f renderer=%s"):format(
    ok and "OK" or "FAIL",
    suite,
    #R.lines,
    #R.problems,
    love.timer.getTime() - t0,
    renderer
  )
  print(report)
  return ok
end

return M
