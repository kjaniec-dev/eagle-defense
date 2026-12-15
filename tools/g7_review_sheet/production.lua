-- luacheck: std luajit+love, globals love
local scene = require("tools.art_review_sheet.scenes")
local layouts = require("tests.fixtures.g7.b2_battlefields")
local config = require("config.presentation")
local arena = require("src.app.states.arena")
local env = require("src.render.env")
local sim = require("src.sim.sim")
local replay = require("src.sim.replay")
local present = require("src.render.presentation")
local fx = require("src.render.fx")
local view = require("src.render.arena_view")
local layout = require("src.render.layout")
local contrast = require("src.app.shader_check").projectile_contrast

local M = {}
local lg = love.graphics
local X, Y, F = config.FIELD_X, config.FIELD_Y, config.FIELD_PX
local C = scene.CODE
local ENVS = { "countryside", "industrial" }
local MATERIALS = { "water", "ice", "brick", "steel", "forest" }
local IDLE = replay.decode_frame("......")

local ctx = {
  stage = 2,
  players = 2,
  rules = 3,
  environments = env.new(),
  read_stage = function(id)
    return love.filesystem.read(("levels/%02d.lua"):format(id))
  end,
}
local st

local function fresh(name)
  ctx.env = name
  if st then
    st:start()
  else
    st = arena.new(ctx)
    st:enter()
  end
  assert(
    st.pres.terrain.profile == config.ENVIRONMENTS[name],
    "capture requires the production profile"
  )
  return st.world
end

local function settings(mode, flash)
  st.post.lights, st.post.bloom = mode ~= "post off", mode ~= "post off"
  st.post.preset = mode == "post off" and "balanced" or mode
  fx.set_flash(st.pres.fx, flash or "full")
end

local function capture()
  local before = sim.hash(st.world)
  local frame = scene.capture(st)
  assert(before == sim.hash(st.world), "drawing mutated the simulation")
  assert(#view.post_fallbacks() == 0, "capture used a shader fallback")
  return frame
end

local function space(w)
  scene.clear(w)
  scene.only(w, {})
  st.pres.decor = {}
  w.tick = 120
end

local function restore_hq(w, x, y)
  w.hq.x, w.hq.y = scene.u(x), scene.u(y)
  st.pres.decor = { present.hq_decor(w) }
end

local function bullet(w, id, x, y, kind, dir)
  local b = {
    id = id,
    owner = 1,
    alive = true,
    x = scene.u(x),
    y = scene.u(y),
    dir = dir or "right",
    faction = (kind == "enemy" or kind == "hammer") and "enemy" or "player",
    archetype = kind == "hammer" and "power" or nil,
    power = kind == "power",
    size = 32,
    speed = kind == "player" and w.tuning.bullet_speed_normal or w.tuning.bullet_speed_fast,
  }
  w.bullets[#w.bullets + 1] = b
  return b
end

local function effects(w)
  local function event(kind, x, y, material, id)
    return {
      type = kind,
      x = scene.u(x),
      y = scene.u(y),
      terrain = material,
      kind = "solid",
      bullet = id,
    }
  end
  present.update(st.pres, {
    event("bullet_hit_solid", 159, 192, "brick", 29),
    event("bullet_hit_solid", 230, 129, "steel", 30),
    { type = "bullet_cancel", a = 31, b = 33, x = scene.u(150), y = scene.u(88) },
    { type = "tank_destroyed", tank = 32, x = scene.u(168), y = scene.u(161) },
  }, w)
end

local function representative(name)
  local w = fresh(name)
  space(w)
  st.stage_name = name == "countryside" and "Mill Pond" or "Cooling Yard"
  for _, material in ipairs(MATERIALS) do
    for _, r in ipairs(layouts[name][material]) do
      scene.fill(w, r[1] * 24, r[2] * 24, (r[1] + r[3]) * 24, (r[2] + r[4]) * 24, C[material])
    end
  end
  local positions = name == "countryside"
      and {
        { 83, 246 },
        { 179, 233 },
        { 38, 13 },
        { 180, 82 },
        { 192, 156 },
        { 121, 177 },
        { 197, 200 },
      }
    or {
      { 83, 219 },
      { 158, 234 },
      { 126, 48 },
      { 180, 123 },
      { 57, 143 },
      { 199, 186 },
      { 177, 198 },
    }
  for i = 1, 2 do
    local p = scene.player(w, i)
    p.present, p.level, p.facing = true, i == 1 and 2 or 1, i == 1 and "up" or "left"
    scene.place(p, unpack(positions[i]))
  end
  scene.player(w, 1).shield = 105
  scene.player(w, 2).stun = 90
  for i, kind in ipairs({ "basic", "fast", "power", "armor" }) do
    local pos = positions[i + 2]
    scene.enemy(
      w,
      kind,
      pos[1],
      pos[2],
      { facing = i % 2 == 0 and "down" or "right", carrier = i == 3 }
    )
  end
  restore_hq(w, 144, 288)
  scene.powerup(w, "grenade", unpack(positions[7]))
  w.prog.clock = 140
  bullet(w, 20, 116, 179, "fast", "up")
  bullet(w, 21, 179, 104, "enemy", "down")
  bullet(w, 22, 68, 153, "power", "right")
  present.update(st.pres, {}, w)
  return w
end

local function seed_matrix(w, bg, y)
  local p = scene.player(w, 1)
  p.present, p.facing, p.shield = true, "right", 0
  local column = { 12, 44, 76, 108, 140, 172, 204, 236, 268 }
  -- The matrix occupies a material strip, with a second strip for tints
  -- and items. Ground samples retain the actual atlas texture by position.
  if bg == "ice" then
    scene.fill(w, 0, y - 6, F, y + 66, C.ice)
  end
  scene.place(p, column[1], y)
  local extras = {}
  for i = 1, 3 do
    local t = {}
    for k, v in pairs(p) do
      t[k] = v
    end
    t.id, t.level = 10 + i, i
    scene.place(t, column[i + 1], y)
    extras[#extras + 1] = t
  end
  local p2 = scene.player(w, 2)
  p2.present, p2.facing, p2.shield = true, "right", 0
  scene.place(p2, column[5], y)
  for i, kind in ipairs({ "basic", "fast", "power", "armor" }) do
    scene.enemy(w, kind, column[i + 5], y, { facing = "right" })
  end
  for i = 1, 3 do
    scene.enemy(w, "armor", column[i], y + 32, { hp = i, facing = "right" })
  end
  scene.enemy(w, "power", column[4], y + 32, { carrier = true, facing = "right" })
  for i = 1, 2 do
    local t = {}
    local original = i == 1 and p or p2
    for k, v in pairs(original) do
      t[k] = v
    end
    t.id, t.shield, t.stun = i + 20, i == 1 and 110 or 0, i == 2 and 90 or 0
    scene.place(t, column[i + 4], y + 32)
    extras[#extras + 1] = t
  end
  for _, t in ipairs(extras) do
    w.tanks[#w.tanks + 1] = t
  end
  local clock = scene.enemy(w, "basic", column[7], y + 32, { facing = "right" })
  restore_hq(w, column[9], y + 32)
  scene.powerup(w, "star", column[8], y + 32)
  return column, clock
end

local function patch_bytes(img, x, y, width, height)
  local crop = love.image.newImageData(width, height)
  crop:paste(img, 0, 0, x, y, width, height)
  local bytes = crop:getString()
  crop:release()
  return bytes
end

local function visibly_changed(full, clear, x, y, size)
  local a, b = patch_bytes(full, x, y, size, size), patch_bytes(clear, x, y, size, size)
  local count = 0
  for i = 1, #a, 4 do
    if a:sub(i, i + 2) ~= b:sub(i, i + 2) then
      count = count + 1
    end
  end
  return count
end

local function validate_matrix(name, mode, bg, write_panel)
  local w = fresh(name)
  space(w)
  settings(mode)
  local y = (bg == "dirt" or bg == "seams") and 60 or 134
  local columns, clock = seed_matrix(w, bg, y)
  clock.present = false
  local shown = capture()
  clock.present, w.prog.clock = true, 110
  local frozen = capture()
  clock.present, w.prog.clock = false, 0
  shown:paste(frozen, X + columns[7] - 3, Y + y + 29, X + columns[7] - 3, Y + y + 29, 30, 30)
  frozen:release()
  local tanks, decor, item = w.tanks, st.pres.decor, w.prog.powerup
  w.tanks, st.pres.decor, w.prog.powerup = {}, {}, nil
  local empty = capture()
  w.tanks, st.pres.decor, w.prog.powerup = tanks, decor, item
  for row = 0, 1 do
    for i, x in ipairs(columns) do
      local n = visibly_changed(shown, empty, X + x, Y + y + row * 32, 24)
      assert(
        n >= 130,
        ("%s %s %s row %d column %d: %d sprite pixels"):format(name, mode, bg, row, i, n)
      )
    end
  end
  empty:release()
  if write_panel then
    write_panel(shown, 0, y - 3, 312, 60)
  end
  shown:release()
end

local function actor_items(name, mode, bg, draw)
  local w = fresh(name)
  space(w)
  settings(mode)
  local y = 81
  if bg == "ice" then
    scene.fill(w, 0, 72, F, 114, C.ice)
  end
  local empty = capture()
  local items = { "star", "grenade", "helmet", "clock", "shovel", "tank" }
  for i, item in ipairs(items) do
    local x = 14 + (i - 1) * 47
    scene.powerup(w, item, x, y)
    for _, tick in ipairs({ 120, 128 }) do
      w.tick = tick
      local show = capture()
      assert(
        visibly_changed(show, empty, X + x, Y + y, 24) >= 210,
        name .. " " .. mode .. " " .. item
      )
      if draw and tick == 120 then
        draw(i, show, x - 8, y - 5, 40, 34)
      end
      show:release()
    end
  end
  empty:release()
end

local function concealment(name, mode, flash, record)
  local w = fresh(name)
  space(w)
  settings(mode, flash)
  scene.fill(w, 108, 84, 180, 144, C.forest)
  scene.fill(w, 96, 108, 108, 120, C.steel)
  local blank = capture()
  local p = scene.player(w, 1)
  p.present, p.shield, p.level = true, 100, 2
  scene.place(p, 126, 102)
  bullet(w, 20, 154, 111, "fast", "right")
  present.update(st.pres, {
    {
      type = "shot",
      tank = p.id,
      bullet = 20,
      dir = "right",
      x = scene.u(153),
      y = scene.u(113),
      tank_x = p.x,
      tank_y = p.y,
    },
  }, w)
  local hidden = capture()
  assert(
    patch_bytes(hidden, X, Y, F, F) == patch_bytes(blank, X, Y, F, F),
    name .. " " .. mode .. " " .. flash .. ": hidden tank, shell or muzzle leaked"
  )
  w.bullets = {}
  scene.place(p, 166, 101)
  local partial = capture()
  assert(visibly_changed(partial, blank, X + 172, Y + 99, 24) >= 60, "exposed tank is invisible")
  if record then
    record(hidden, partial)
  end
  blank:release()
  hidden:release()
  partial:release()
end

local function fixture_removal()
  local w = fresh("industrial")
  space(w)
  scene.fill(w, 96, 108, 108, 120, C.steel)
  scene.fill(w, 108, 84, 180, 144, C.forest)
  settings("balanced")
  local b = capture()
  local site = assert(st.pres.terrain.fixtures[1])
  assert(#st.pres.terrain.fixtures == 1)
  local function count()
    local n, e = 0, 0
    local stamps = view.post_state().ls
    for i = 1, stamps.n do
      local l = stamps.lights[i]
      if l.kind == "lamp" then
        assert(l.s == 1 and l.r == 18)
        n = n + 1
      end
    end
    for i = 1, stamps.ne do
      if stamps.emissive[i].kind == "lamp" then
        e = e + 1
      end
    end
    return n, e
  end
  for _, flash in ipairs(scene.FLASH_MODES) do
    settings("cinematic", flash)
    capture():release()
    local n, e = count()
    assert(n == 1 and e == 2, "one steady fixture required in " .. flash)
  end
  settings("balanced", "full")
  bullet(w, 20, site.x + 1, site.y + 10, "power", "up")
  st:tick(IDLE)
  local a = capture()
  assert(
    w.cells[site.index] == C.empty and #st.pres.terrain.fixtures == 0,
    "steel destruction retained lamp"
  )
  local n, e = count()
  assert(n == 0 and e == 0, "orphan lamp stamp")
  assert(
    visibly_changed(a, b, X + site.x - 3, Y + site.y - 3, 12) >= 36,
    "lamp destruction has no rendered effect"
  )
  return b, a, site
end

local function projectiles(name, mode, flash, record)
  local w = fresh(name)
  space(w)
  settings(mode, flash)
  scene.fill(w, 60, 42, 114, 96, C.water)
  scene.fill(w, 120, 42, 174, 96, C.ice)
  scene.fill(w, 180, 42, 234, 96, C.brick)
  scene.fill(w, 240, 48, 288, 96, C.steel)
  scene.fill(w, 60, 138, 108, 186, C.forest)
  local sites = {
    { 24, 49 },
    { 47, 62 },
    { 91, 61 },
    { 103, 92 },
    { 141, 61 },
    { 166, 89 },
    { 175, 61 },
    { 235, 65 },
    { 109, 162 },
    { 133, 129 },
    { 216, 212 },
    { 260, 173 },
  }
  local core, patch, samples = math.huge, math.huge, 0
  for i, pos in ipairs(sites) do
    local raw =
      bullet(w, 40 + i, pos[1], pos[2], ({ "player", "fast", "enemy", "hammer" })[(i - 1) % 4 + 1])
    local full = capture()
    st.probe = { hide_bullet = raw.id }
    local bg = capture()
    st.probe = nil
    local b = layout.build(w, 24, X, Y).bullets[1]
    local c, p = contrast(st, full, bg, b, raw)
    assert(
      c and c >= 7 and p >= 4.5,
      ("%s %s %s projectile at %d,%d %.2f / %.2f"):format(
        name,
        mode,
        flash,
        pos[1],
        pos[2],
        c or 0,
        p or 0
      )
    )
    core, patch, samples = math.min(core, c), math.min(patch, p), samples + 1
    if record then
      record(i, pos, full)
    end
    w.bullets = {}
    full:release()
    bg:release()
  end
  print(
    ("G7 C1 %s %s %s samples=%d core_outline=%.2f tone_background=%.2f"):format(
      name,
      mode,
      flash,
      samples,
      core,
      patch
    )
  )
end

local function panel(w, h, title)
  local canvas = lg.newCanvas(w, h, { dpiscale = 1 })
  canvas:setFilter("nearest", "nearest")
  lg.setCanvas(canvas)
  lg.clear(0.06, 0.07, 0.09, 1)
  lg.setColor(1, 1, 1, 1)
  lg.print(title .. "  |  SANDBOX (llvmpipe)  |  TEST-ONLY BATTLEFIELD", 8, 5)
  lg.setCanvas()
  return canvas
end

local function caption(canvas, text, x, y)
  lg.setCanvas(canvas)
  lg.setColor(1, 1, 1, 1)
  lg.print(text, x, y)
  lg.setCanvas()
end

local function paste(canvas, img, sx, sy, w, h, x, y, scale)
  local tex = lg.newImage(img)
  tex:setFilter("nearest", "nearest")
  local quad = lg.newQuad(sx, sy, w, h, img:getDimensions())
  lg.setCanvas(canvas)
  lg.setColor(1, 1, 1, 1)
  lg.draw(tex, quad, x, y, 0, scale or 1, scale or 1)
  lg.setCanvas()
  tex:release()
  quad:release()
end

local function sprites(name, output)
  local panel_canvas = output and panel(650, 504, name:upper() .. " READABILITY")
  local bgs = { "ground", name == "countryside" and "dirt" or "seams", "ice" }
  if panel_canvas then
    caption(panel_canvas, "P1 levels 0–3 / P2 / Sentinel / Wasp / Hammer / Bastion", 8, 24)
    caption(panel_canvas, "Bastion 1–3 / Carrier / Shield / Stun / Clock / Power-up / HQ", 8, 41)
  end
  for row, bg in ipairs(bgs) do
    for i, mode in ipairs({ "post off", "balanced" }) do
      local px, py = 8 + (i - 1) * 322, 60 + (row - 1) * 90
      if panel_canvas then
        caption(panel_canvas, bg .. " / " .. mode, px, py)
      end
      local draw = panel_canvas
        and function(img, x, y, w, h)
          paste(panel_canvas, img, X + x, Y + y, w, h, px, py + 18)
        end
      validate_matrix(name, mode, bg, draw)
    end
  end
  for row, bg in ipairs({ "ground", "ice" }) do
    for i, mode in ipairs({ "post off", "balanced" }) do
      local px, py = 8 + (i - 1) * 322, 329 + (row - 1) * 72
      if panel_canvas then
        caption(panel_canvas, "Six pickups / " .. bg .. " / " .. mode, px, py)
      end
      local draw = panel_canvas
        and function(index, img, x, y, w, h)
          paste(panel_canvas, img, X + x, Y + y, w, h, px + (index - 1) * 46, py + 18)
        end
      actor_items(name, mode, bg, draw)
    end
  end
  if output then
    output(name .. "-readability", panel_canvas)
  end
end

function M.run(output, animation)
  local before, after
  for _, name in ipairs(ENVS) do
    sprites(name, output)
    for _, mode in ipairs({ "post off", "balanced", "cinematic" }) do
      for _, flash in ipairs(scene.FLASH_MODES) do
        concealment(name, mode, flash)
        projectiles(name, mode, flash)
      end
    end
    if output then
      local w = representative(name)
      local shot = panel(656, 388, name:upper() .. " REPRESENTATIVE")
      settings("balanced")
      local image = capture()
      paste(shot, image, 0, 0, 640, 360, 8, 22)
      image:release()
      output(name .. "-representative", shot)

      local access = panel(960, 362, name:upper() .. " FLASH MODES / BALANCED")
      effects(w)
      for i, flash in ipairs(scene.FLASH_MODES) do
        settings("balanced", flash)
        local pixels = capture()
        caption(access, flash, 8 + (i - 1) * 320, 28)
        paste(access, pixels, X, Y, F, F, 4 + (i - 1) * 320, 46)
        pixels:release()
      end
      output(name .. "-flash", access)

      local projectile_sheet = panel(600, 212, name:upper() .. " PROJECTILES / CINEMATIC")
      local labels = {
        "Open ground",
        "Track / paint",
        "Water",
        "Shore",
        "Ice",
        "Ice edge",
        "Brick edge",
        "Steel edge",
        "Canopy edge",
        "Ground detail",
        "Ground",
        "Ground",
      }
      projectiles(name, "cinematic", "full", function(index, pos, img)
        local x, y = 8 + ((index - 1) % 6) * 98, 28 + math.floor((index - 1) / 6) * 90
        caption(projectile_sheet, labels[index], x, y)
        paste(projectile_sheet, img, X + pos[1] - 11, Y + pos[2] - 10, 25, 22, x, y + 18, 3)
      end)
      output(name .. "-projectiles", projectile_sheet)

      representative(name)
      settings("balanced", "off")
      local close = panel(548, 368, name:upper() .. " DETAILS")
      local terrain_frame = capture()
      caption(close, "Bank and water", 8, 25)
      paste(close, terrain_frame, X + 15, Y + 73, 92, 48, 8, 44, 2)
      caption(close, "Ice edge and wall", 208, 25)
      local ix, iy = name == "countryside" and 204 or 199, 222
      paste(close, terrain_frame, X + ix, Y + iy, 86, 62, 208, 44, 2)
      caption(
        close,
        name == "countryside" and "Dirt track / masonry boundary" or "Slabs / hazard paint",
        8,
        150
      )
      local bx, by = name == "countryside" and 65 or 69, name == "countryside" and 170 or 167
      paste(close, terrain_frame, X + bx, Y + by, 90, 47, 8, 170, 2)
      terrain_frame:release()
      concealment(name, "balanced", "full", function(hidden, partial)
        caption(close, "Hidden with shield and shot / partial at edge", 8, 272)
        paste(close, hidden, X + 90, Y + 85, 98, 36, 8, 291, 2)
        paste(close, partial, X + 90, Y + 85, 98, 36, 208, 291, 2)
      end)
      if name == "industrial" then
        local lamp_before, lamp_after, site = fixture_removal()
        caption(close, "Lamp / destroyed anchor", 208, 169)
        paste(close, lamp_before, X + site.x - 9, Y + site.y - 9, 24, 24, 208, 190, 3)
        paste(close, lamp_after, X + site.x - 9, Y + site.y - 9, 24, 24, 292, 190, 3)
        lamp_before:release()
        lamp_after:release()
      end
      output(name .. "-details", close)
      if animation then
        w = representative(name)
        settings("balanced", "off")
        local frames = {}
        local clip = lg.newCanvas(F, F + 22, { dpiscale = 1 })
        lg.setCanvas(clip)
        lg.clear(0.06, 0.07, 0.09, 1)
        lg.setCanvas()
        caption(clip, name:upper() .. " / SANDBOX / TEST LAYOUT", 5, 3)
        for i = 0, 23 do
          w.tick = 120 + i * 6
          local frame = capture()
          paste(clip, frame, X, Y, F, F, 0, 22)
          local img = clip:newImageData()
          frames[#frames + 1] = img:encode("png"):getString()
          img:release()
          frame:release()
        end
        clip:release()
        animation(name, frames)
      end
    end
  end
  if not output then
    before, after = fixture_removal()
    before:release()
    after:release()
  end
  print("G7 PRODUCTION ART OK two installed atlases, silhouettes, concealment and lamp removal")
end

return M
