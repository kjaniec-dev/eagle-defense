-- luacheck: std luajit+love, globals love
-- The review panels (G5_PLAN §8.7). Each builder returns a sheet
-- (tools/art_review_sheet/sheet.lua) built from crops of real frames drawn
-- by the presentation (scenes.lua); `checks` collects the verification lines
-- the tool prints and writes into the README.

local S = require("tools.art_review_sheet.scenes")
local sheet_mod = require("tools.art_review_sheet.sheet")
local g5sheet = require("tools.lib.g5sheet")
local powerups = require("src.sim.powerups")
local atlas = require("src.render.atlas")

local M = {}

local CODE = S.CODE
local SANDBOX = "SANDBOX EVIDENCE: LINUX, XVFB, SOFTWARE GL. NOT NATIVE."

-- A 36 px crop around a 24 px tile at field pixel (tx, ty): 6 px margin.
local CROP = 36
local MARGIN = 6

local function crop(img, fx, fy, w, h, sh, x, y)
  -- (fx, fy): field pixel of the crop's top-left
  sh:outline(x - 1, y - 1, w + 2, h + 2, g5sheet.PANEL)
  sh:paste(img, S.FX0 + fx, S.FY0 + fy, w, h, x, y)
end

local function header(sh, title, sub)
  sh:text(title, 2, 2, "white")
  if sub then
    sh:text(sub, 2, 9, g5sheet.DIM)
  end
end

local function footer(sh, lines)
  local y = sh.h - 2 - #lines * 7
  for i, l in ipairs(lines) do
    sh:text(l, 2, y + (i - 1) * 7, i == #lines and g5sheet.DIM or "white")
  end
end

-- ------------------------------------------------------------ A: items

local BACKGROUNDS = {
  { "GROUND", nil },
  { "FOREST", CODE.forest },
  { "ICE", CODE.ice },
  { "STEEL", "steel" },
}

local function items_scene(kind, frame, bg)
  local st = S.state({ flash = "full" })
  local w = st.world
  S.clear(w)
  S.only(w, {})
  local tx, ty = 72, 72
  local x0, y0, x1, y1 = tx - MARGIN, ty - MARGIN, tx + 24 + MARGIN, ty + 24 + MARGIN
  if bg == "steel" then
    S.fill(w, x0, y0, tx, y1, CODE.steel)
    S.fill(w, tx + 24, y0, x1, y1, CODE.steel)
  elseif bg then
    S.fill(w, x0, y0, x1, y1, bg)
  end
  S.powerup(w, kind, tx, ty)
  w.tick = frame == 2 and 12 or 0
  return S.capture(st), x0, y0
end

function M.items(checks)
  local kinds = powerups.KINDS
  -- the atlas and the sim must agree on the six kinds
  local meta = atlas.get(atlas.ITEMS).meta.sprites.powerup.rects
  for _, k in ipairs(kinds) do
    assert(meta[k], "review: no atlas icon for power-up " .. k)
  end
  local labw, pitch, gap = 32, CROP + 2, 4
  local W = labw + 8 * pitch + 3 * gap + 6
  local top = 28
  local H = top + #kinds * pitch + 22
  local sh = sheet_mod.new(W, H)
  header(
    sh,
    "G5 POWER-UP ICONS: BOTH PULSE FRAMES ON EVERY GROUND",
    "REAL PRESENTATION, 1 TEXEL = 1 PX"
  )
  for gi, bgs in ipairs(BACKGROUNDS) do
    local gx = labw + (gi - 1) * (2 * pitch + gap)
    sh:text(bgs[1], gx + 2, 15, "white")
    for f = 1, 2 do
      sh:text("F" .. f, gx + (f - 1) * pitch + 14, 21, g5sheet.DIM)
    end
  end
  for ki, kind in ipairs(kinds) do
    local y = top + (ki - 1) * pitch
    sh:text(kind, 2, y + 15, "white")
    for gi, bgs in ipairs(BACKGROUNDS) do
      for f = 1, 2 do
        local img, x0, y0 = items_scene(kind, f, bgs[2])
        local x = labw + (gi - 1) * (2 * pitch + gap) + (f - 1) * pitch + 1
        crop(img, x0, y0, CROP, CROP, sh, x, y + 1)
      end
    end
  end
  footer(sh, {
    "ICON IS DRAWN ABOVE THE FOREST CANOPY. ICE AND STEEL ARE THE REAL TERRAIN TILES.",
    SANDBOX,
  })
  checks[#checks + 1] = ("items: %d icons x 2 pulse frames x 4 grounds = %d real frames"):format(
    #kinds,
    #kinds * 8
  )
  return sh
end

-- ------------------------------------------------------------ B, C, D: cues

local TX, TY = 72, 72 -- the tank tile of every cue cell (field pixels)
local PITCH = CROP + 2
local LABW = 42

-- A frame with one tank scene. opts: flash, lit, tick, players, forest
-- (rectangle { x0, y0, x1, y1 } filled with forest), setup(w) -> the tank to
-- show (every other tank is removed from view), absent (hide it: the
-- "same frame without the tank" of a concealment check), item (a power-up
-- kind drawn at the item tile).
local function tank_frame(o)
  local st = S.state({ flash = o.flash or "full", lit = o.lit, players = o.players or 1 })
  local w = st.world
  S.clear(w)
  if o.forest then
    S.fill(w, o.forest[1], o.forest[2], o.forest[3], o.forest[4], CODE.forest)
  end
  local t = o.setup(w)
  S.only(w, { t })
  if o.absent then
    t.present = false
  end
  if o.item then
    S.powerup(w, o.item, TX + 36, TY)
  end
  w.tick = o.tick or 0
  return S.capture(st)
end

local function tank_cell(sh, o, x, y, wide)
  local img = tank_frame(o)
  crop(img, TX - MARGIN, TY - MARGIN, wide or CROP, CROP, sh, x, y)
  return img
end

local function section(sh, y, title)
  sh:fill(0, y, sh.w, 7, g5sheet.PANEL)
  sh:text(title, 2, y + 1, "white")
  return y + 9
end

local function colhead(sh, x, y, text)
  sh:text(text, x, y, g5sheet.DIM)
end

-- The battlefield region of a frame as raw bytes (the side panels carry the
-- HUD, which legitimately differs when a tank is absent).
local function field_bytes(img)
  local d = love.image.newImageData(312, 312)
  d:paste(img, 0, 0, S.FX0, S.FY0, 312, 312)
  return d:getString()
end

-- Verifies that a frame with the tank equals the frame without it (the
-- tank is fully concealed: no sprite, no cue, no light or glow stamp).
local function conceal_check(checks, label, o)
  local with = tank_frame(o)
  local without_o = {}
  for k, v in pairs(o) do
    without_o[k] = v
  end
  without_o.absent = true
  local without = tank_frame(without_o)
  local same = field_bytes(with) == field_bytes(without)
  checks[#checks + 1] = ("%s: the battlefield with the concealed tank %s the one without"):format(
    label,
    same and "is byte-identical to" or "DIFFERS from"
  )
  assert(same, "review: concealment broken for " .. label)
end

local function carrier_setup(w)
  local t = S.enemy(w, "basic", TX, TY, { carrier = true })
  return t
end

local function base_enemy_setup(w)
  return S.enemy(w, "basic", TX, TY)
end

local function player_setup(slot, shield)
  return function(w)
    local t = S.player(w, slot)
    S.place(t, TX, TY)
    t.shield = shield
    return t
  end
end

local function clock_setup(arch, carrier)
  return function(w)
    w.prog.clock = w.tuning.clock_ticks
    return S.enemy(w, arch, TX, TY, { carrier = carrier or nil })
  end
end

local FOREST_ITEM = { TX - MARGIN, TY - MARGIN, TX + 36 + 24 + MARGIN, TY + 24 + MARGIN }
local ITEM_CROP = 72 -- tank tile, 12 px gap, item tile, margins
local FOREST_ONE = { TX - MARGIN, TY - MARGIN, TX + 24 + MARGIN, TY + 24 + MARGIN }

function M.cues(checks)
  local W = LABW + 3 * PITCH + 2 * (ITEM_CROP + 2) + 4
  local sec_h = 9 + 7 -- section bar + column heads
  local H = 16 + (sec_h + 3 * PITCH + 10) + (sec_h + 4 * PITCH + 17) + (sec_h + 4 * PITCH + 10) + 24
  local sh = sheet_mod.new(W, H)
  header(sh, "G5 CUES: CARRIER, SHIELD RING, CLOCK TINT", "REAL PRESENTATION, 1 TEXEL = 1 PX")
  local y = 16
  local function col(n)
    return LABW + n * PITCH + 1
  end
  local FX_UNLIT, FX_LIT = col(3), col(3) + ITEM_CROP + 2

  -- B: carrier cue ---------------------------------------------------
  y = section(sh, y, "B  CARRIER CUE ON AN ENEMY BASIC TANK")
  for i, h in ipairs({ "BASE", "PHASE 1", "PHASE 2" }) do
    colhead(sh, col(i - 1) + 1, y, h)
  end
  colhead(sh, FX_UNLIT + 1, y, "FOREST UNLIT")
  colhead(sh, FX_LIT + 1, y, "FOREST LIT")
  y = y + 7
  local mode_names = { full = "FULL", reduced = "REDUCED", off = "OFF" }
  for _, mode in ipairs(S.FLASH_MODES) do
    sh:text(mode_names[mode], 2, y + 15, "white")
    tank_cell(sh, { flash = mode, tick = 0, setup = base_enemy_setup }, col(0), y + 1)
    tank_cell(sh, { flash = mode, tick = 0, setup = carrier_setup }, col(1), y + 1)
    tank_cell(sh, { flash = mode, tick = 12, setup = carrier_setup }, col(2), y + 1)
    local fo =
      { flash = mode, tick = 12, setup = carrier_setup, forest = FOREST_ITEM, item = "star" }
    tank_cell(sh, fo, FX_UNLIT, y + 1, ITEM_CROP)
    conceal_check(checks, "carrier under forest, flash " .. mode .. ", unlit", fo)
    fo.lit = true
    tank_cell(sh, fo, FX_LIT, y + 1, ITEM_CROP)
    conceal_check(checks, "carrier under forest, flash " .. mode .. ", lit", fo)
    y = y + PITCH
  end
  sh:text(
    "FOREST: THE CARRIER IS UNDER THE CANOPY (NO CUE), THE ITEM IS ABOVE IT.",
    2,
    y + 1,
    g5sheet.DIM
  )
  y = y + 10

  -- C: shield ring ----------------------------------------------------
  y = section(sh, y, "C  SHIELD RING (SPAWN SHIELD = HELMET: ONE RING)")
  for i, h in ipairs({ "NONE", "RING 1", "RING 2", "RING 3", "FOREST", "FOREST LIT" }) do
    colhead(sh, col(i - 1) + 1, y, h)
  end
  y = y + 7
  local shield_rows = {
    { "P1 FULL", 1, "full", { 0, 4, 8 } },
    { "P2 FULL", 2, "full", { 0, 4, 8 } },
    { "P1 REDUCED", 1, "reduced", { 0, 12, 24 } },
    { "P1 OFF", 1, "off", { 0, 4, 8 } },
  }
  for _, r in ipairs(shield_rows) do
    local label, slot, mode, ticks = r[1], r[2], r[3], r[4]
    sh:text(label, 2, y + 15, "white")
    local base = { flash = mode, players = 2, tick = 0, setup = player_setup(slot, 0) }
    tank_cell(sh, base, col(0), y + 1)
    for i, tick in ipairs(ticks) do
      local o = { flash = mode, players = 2, tick = tick, setup = player_setup(slot, 600) }
      tank_cell(sh, o, col(i), y + 1)
    end
    if mode == "full" then
      local fo = {
        flash = mode,
        players = 2,
        tick = 4,
        setup = player_setup(slot, 600),
        forest = FOREST_ONE,
      }
      tank_cell(sh, fo, col(4), y + 1)
      conceal_check(checks, ("P%d shield under forest, unlit"):format(slot), fo)
      fo.lit = true
      tank_cell(sh, fo, col(5), y + 1)
      conceal_check(checks, ("P%d shield under forest, lit"):format(slot), fo)
    end
    y = y + PITCH
  end
  sh:text("FOREST: THE SHIELDED TANK IS UNDER THE CANOPY, NOTHING SHOWS.", 2, y + 1, g5sheet.DIM)
  sh:text(
    "RING FRAMES ADVANCE EVERY 4 TICKS (FULL), 12 (REDUCED), STILL (OFF).",
    2,
    y + 8,
    g5sheet.DIM
  )
  y = y + 17

  -- D: Clock tint -----------------------------------------------------
  y = section(sh, y, "D  CLOCK TINT (FROZEN ENEMIES)")
  for i, h in ipairs({ "BASE", "FULL", "REDUCED", "OFF", "CARRIER", "FOREST" }) do
    colhead(sh, col(i - 1) + 1, y, h)
  end
  colhead(sh, col(6) + 1, y, "LIT")
  y = y + 7
  local archs = { "basic", "fast", "power", "armor" }
  for _, arch in ipairs(archs) do
    sh:text(arch, 2, y + 15, "white")
    local function base_of(w)
      return S.enemy(w, arch, TX, TY)
    end
    tank_cell(sh, { tick = 0, setup = base_of }, col(0), y + 1)
    local frames = {}
    for i, mode in ipairs(S.FLASH_MODES) do
      local o = { flash = mode, tick = 0, setup = clock_setup(arch) }
      frames[i] = tank_cell(sh, o, col(i), y + 1)
    end
    local same = frames[1]:getString() == frames[2]:getString()
      and frames[1]:getString() == frames[3]:getString()
    checks[#checks + 1] = ("clock tint %s: full, reduced and off frames are %s"):format(
      arch,
      same and "byte-identical (the tint is steady)" or "DIFFERENT"
    )
    tank_cell(sh, { tick = 0, setup = clock_setup(arch, true) }, col(4), y + 1)
    local fo = { tick = 0, setup = clock_setup(arch), forest = FOREST_ONE }
    tank_cell(sh, fo, col(5), y + 1)
    conceal_check(checks, "frozen " .. arch .. " under forest, unlit", fo)
    fo.lit = true
    tank_cell(sh, fo, col(6), y + 1)
    conceal_check(checks, "frozen " .. arch .. " under forest, lit", fo)
    y = y + PITCH
  end
  sh:text(
    "CARRIER: A FROZEN CARRIER KEEPS ITS RED CUE (THE CUE OUTRANKS THE TINT).",
    2,
    y + 1,
    g5sheet.DIM
  )
  footer(sh, { SANDBOX })
  return sh
end

-- ------------------------------------------------------------ E: shovel

local hq = require("src.sim.hq")
local shovel = require("src.sim.shovel")

-- The HQ crop in field pixels: the box plus the enclosure and a margin.
local HQ_CROP = { x = 120, y = 264, w = 72, h = 48 }

-- One shovel frame. o: flash, tick, left (shovel.left after the fortify),
-- gap (cells of block 3 shot open), pending (a tank partly on blocks 5 and 7
-- whose cells were shot away first), restore (expire the shovel at once).
local function shovel_frame(o)
  local st = S.state({ flash = o.flash or "full" })
  local w = st.world
  -- a plain field: only the enclosure stays, brick, as the level loads it
  S.clear(w)
  for _, idx in ipairs(hq.enclosure_cells()) do
    w.cells[idx] = CODE.brick
  end
  local keep = {}
  if o.pending then
    for _, b in ipairs({ 5, 7 }) do
      local _, _, cells = shovel.block(b)
      for _, idx in ipairs(cells) do
        w.cells[idx] = CODE.empty
      end
    end
    local t = S.player(w, 1)
    S.place(t, 114, 288)
    t.shield = 0
    keep[1] = t
  end
  S.only(w, keep)
  if o.fortify ~= false then
    S.fortify(w, o.left)
  end
  if o.gap then
    local _, _, cells = shovel.block(3)
    for _, n in ipairs(o.gap) do
      w.cells[cells[n]] = CODE.empty
    end
  end
  if o.restore then
    w.prog.shovel.left = 1
    shovel.upkeep(w, function() end)
  end
  w.tick = o.tick or 0
  return S.capture(st), w
end

local SHOVEL_FRAMES = {
  { "BRICK", "(DEFAULT)", { fortify = false } },
  { "STEEL", "(FORTIFIED)", { left = 1800 } },
  { "WARN: STEEL", "LOOK (FULL)", { left = 120, tick = 0 } },
  { "WARN: BRICK", "LOOK (FULL)", { left = 120, tick = 12 } },
  { "WARN + GAP", "SHOT OPEN", { left = 120, tick = 12, gap = { 1, 2 } } },
  { "WARN + PENDING", "BLOCK, TANK ON IT", { left = 120, tick = 12, pending = true } },
  { "WARN: BRICK", "LOOK (REDUCED)", { left = 120, tick = 30, flash = "reduced" } },
  { "FLASH OFF:", "STEADY STEEL", { left = 120, tick = 12, flash = "off" } },
  { "RESTORED", "FRESH BRICK", { restore = true } },
}

function M.shovel(checks)
  local cw, ch = HQ_CROP.w, HQ_CROP.h
  local g = g5sheet.grid(#SHOVEL_FRAMES, 3, cw + 2, ch + 2 + 14, 4, 2, 20)
  local sh = sheet_mod.new(g.w + 2, g.h + 30)
  header(sh, "G5 SHOVEL: HQ ENCLOSURE STATES", "REAL PRESENTATION, 1 TEXEL = 1 PX")
  for i, f in ipairs(SHOVEL_FRAMES) do
    local o = f[3]
    local img, w = shovel_frame(o)
    local x, y = g.cells[i][1] + 1, g.cells[i][2] + 1
    crop(img, HQ_CROP.x, HQ_CROP.y, cw, ch, sh, x, y)
    sh:text(f[1], x, y + ch + 2, "white")
    sh:text(f[2], x, y + ch + 8, g5sheet.DIM)
    -- the F4 contract on this very world: the cells the warning may paint
    -- are exactly the steel cells of `steel` blocks
    local warn = require("src.render.progress_fx").shovel_warning(
      {},
      w.prog.shovel,
      w.tuning.shovel_warning_ticks,
      w.tick,
      o.flash or "full"
    )
    if warn and warn.on then
      local render_check = require("src.app.render_check")
      local covered = render_check.warning_cells(w, warn)
      local steel = 0
      for _, idx in ipairs(covered) do
        assert(w.cells[idx] == CODE.steel, "review: warning over a non-steel cell")
        steel = steel + 1
      end
      checks[#checks + 1] = ("shovel %s %s: warning covers %d cells, all steel"):format(
        f[1],
        f[2],
        steel
      )
    end
  end
  footer(sh, {
    "WARNING WINDOW: LAST 180 TICKS. THE BLINK IS DRAWN",
    "ONLY OVER STEEL CELLS OF STEEL BLOCKS (NEVER OVER A GAP).",
    SANDBOX,
  })
  return sh
end

-- ------------------------------------------------------------ F: HUD, overlays

local STRIP_W = 164
local CANVAS_W, CANVAS_H = 640, 360

-- A rules-2 stage frame with player entries arranged. o: players, flash,
-- tick, clock (fraction of clock_ticks), shovel (fraction of shovel_ticks,
-- or a tick count when `shovel_left`), p = { [slot] = { score, lives, kills,
-- shield (fraction of helmet_ticks), out } }, overlay.
local function hud_state(o)
  local st = S.state({ players = o.players, flash = o.flash })
  local w = st.world
  local prog, tu = w.prog, w.tuning
  for slot, d in pairs(o.p) do
    local pp = prog.players[slot]
    pp.score, pp.lives, pp.out = d.score, d.lives, d.out == true
    pp.next_extra = tu.extra_life_score * (math.floor(d.score / tu.extra_life_score) + 1)
    pp.stage_kills = { d.kills[1], d.kills[2], d.kills[3], d.kills[4] }
    local t = S.player(w, slot)
    t.shield = math.floor(tu.helmet_ticks * d.shield)
    if d.out then
      t.present = false
    end
  end
  prog.clock = math.floor(tu.clock_ticks * (o.clock or 0))
  prog.shovel.left = o.shovel_left or math.floor(tu.shovel_ticks * (o.shovel or 0))
  w.tick = o.tick or 0
  st.overlay = o.overlay
  return st
end

local HUD_STATES = {
  {
    "1P: STAGE START",
    {
      players = 1,
      p = { { score = 0, lives = 3, kills = { 0, 0, 0, 0 }, shield = 0.3 } },
    },
  },
  {
    "1P: EFFECTS RUNNING",
    {
      players = 1,
      clock = 0.5,
      shovel = 0.6,
      p = { { score = 14500, lives = 2, kills = { 5, 3, 2, 1 }, shield = 0.6 } },
    },
  },
  {
    "2P: ALL EFFECTS",
    {
      players = 2,
      clock = 0.7,
      shovel = 0.4,
      p = {
        { score = 8200, lives = 2, kills = { 4, 2, 1, 1 }, shield = 0.8 },
        { score = 4300, lives = 3, kills = { 2, 3, 0, 0 }, shield = 0.4 },
      },
    },
  },
  {
    "2P: P2 OUT, SHOVEL WARNING",
    {
      players = 2,
      clock = 0.2,
      shovel_left = 120,
      tick = 8,
      p = {
        { score = 23800, lives = 1, kills = { 9, 6, 3, 2 }, shield = 0 },
        { score = 9100, lives = 0, kills = { 3, 2, 1, 0 }, shield = 0, out = true },
      },
    },
  },
}

local function strips(sh, img, x, y)
  sh:paste(img, 0, 0, STRIP_W, CANVAS_H, x, y)
  sh:paste(img, CANVAS_W - STRIP_W, 0, STRIP_W, CANVAS_H, x + STRIP_W + 4, y)
  sh:fill(x + STRIP_W, y, 4, CANVAS_H, g5sheet.PANEL)
end

function M.hud(checks)
  local cw = 2 * STRIP_W + 4
  local g = g5sheet.grid(#HUD_STATES, 2, cw, CANVAS_H + 10, 6, 2, 24)
  local sh = sheet_mod.new(g.w + 2, g.h + 120)
  header(
    sh,
    "G5 HUD STATES (RULES 2), BATTLEFIELD CUT OUT",
    "LEFT PANEL, THEN RIGHT PANEL OF EACH STATE"
  )
  for i, hs in ipairs(HUD_STATES) do
    local x, y = g.cells[i][1], g.cells[i][2]
    sh:text(hs[1], x, y, "white")
    strips(sh, S.capture(hud_state(hs[2])), x, y + 8)
  end
  -- the Shovel bar in its warning window, per flash mode and phase
  local by = g.h + 6
  sh:text(
    "SHOVEL BAR IN THE WARNING WINDOW: PHASE 1 (LEFT) AND PHASE 2 (RIGHT) PER FLASH MODE",
    2,
    by,
    "white"
  )
  local spec = {
    { "FULL", "full", { 0, 8 } },
    { "REDUCED", "reduced", { 0, 30 } },
    { "OFF", "off", { 0, 8 } },
  }
  for r, sp in ipairs(spec) do
    local y = by + 9 + (r - 1) * 31
    sh:text(sp[1], 2, y + 10, g5sheet.DIM)
    for k, tick in ipairs(sp[3]) do
      local st = hud_state({
        players = 1,
        flash = sp[2],
        tick = tick,
        shovel_left = 120,
        p = { { score = 0, lives = 3, kills = { 0, 0, 0, 0 }, shield = 0 } },
      })
      local x = 40 + (k - 1) * 154
      sh:fill(x - 1, y - 1, 152, 29, g5sheet.PANEL)
      sh:paste(S.capture(st), 8, 276, 150, 27, x, y)
    end
  end
  checks[#checks + 1] = ("hud: %d states (1P and 2P, rules 2), 6 Shovel bar frames"):format(
    #HUD_STATES
  )
  footer(sh, { SANDBOX })
  return sh
end

local function tally_rows(tu, players, scale)
  local rows = {}
  for slot = 1, players do
    local kills = { 8 - slot, 5, 4, 3 + slot }
    local points, sum = {}, 0
    for i = 1, 4 do
      points[i] = kills[i] * tu.score_kill[i]
      sum = sum + points[i]
    end
    local pickups = 2 + slot
    local pp = pickups * tu.score_powerup
    rows[slot] = {
      kills = kills,
      points = points,
      pickups = pickups,
      pickup_points = pp,
      stage_score = sum + pp,
      total_score = (sum + pp) * scale + 1500 * (slot - 1),
    }
  end
  return rows
end

function M.overlays(checks)
  local st0 = S.state({ players = 2 })
  local tu = st0.world.tuning
  local OV = {
    {
      "TALLY 2P, READY",
      2,
      {
        kind = "tally",
        stage = 2,
        players = 2,
        rows = tally_rows(tu, 2, 2),
        grenade = 3,
        ready = true,
      },
    },
    {
      "TALLY 1P, NOT READY",
      1,
      {
        kind = "tally",
        stage = 1,
        players = 1,
        rows = tally_rows(tu, 1, 1),
        grenade = 0,
        ready = false,
      },
    },
    {
      "GAME OVER: HQ DESTROYED",
      1,
      { kind = "game_over", reason = "hq_destroyed", stage = 2, players = 1, scores = { 14500 } },
    },
    {
      "GAME OVER: ALL TANKS LOST",
      2,
      {
        kind = "game_over",
        reason = "players_out",
        stage = 2,
        players = 2,
        scores = { 23800, 9100 },
      },
    },
    {
      "CAMPAIGN COMPLETE 2P",
      2,
      {
        kind = "campaign_complete",
        players = 2,
        scores = { 48200, 31900 },
        kills = { { 21, 14, 9, 6 }, { 17, 12, 8, 4 } },
      },
    },
    {
      "CAMPAIGN COMPLETE 1P",
      1,
      {
        kind = "campaign_complete",
        players = 1,
        scores = { 36400 },
        kills = { { 25, 17, 11, 8 } },
      },
    },
  }
  local g = g5sheet.grid(#OV, 3, 312, 312 + 10, 6, 2, 24)
  local sh = sheet_mod.new(g.w + 2, g.h + 16)
  header(sh, "G5 OVERLAYS (SAMPLE DATA, SRC/UI/OVERLAYS.LUA)", "BATTLEFIELD REGION, 1 TEXEL = 1 PX")
  for i, ov in ipairs(OV) do
    local x, y = g.cells[i][1], g.cells[i][2]
    local st = hud_state({
      players = ov[2],
      p = ov[2] == 1 and { { score = 0, lives = 3, kills = { 0, 0, 0, 0 }, shield = 0 } } or {
        { score = 0, lives = 3, kills = { 0, 0, 0, 0 }, shield = 0 },
        { score = 0, lives = 3, kills = { 0, 0, 0, 0 }, shield = 0 },
      },
      overlay = ov[3],
    })
    sh:text(ov[1], x, y, "white")
    sh:paste(S.capture(st), S.FX0, S.FY0, 312, 312, x, y + 8)
  end
  checks[#checks + 1] = ("overlays: %d sample overlays drawn by src/ui/overlays.lua"):format(#OV)
  footer(sh, { SANDBOX })
  return sh
end

-- ------------------------------------------------------------ G: worst case

local worst_cache

-- The worst-case frame through the real render-check scenario
-- (src/app/render_check_g5.lua): the same stage bot, the same pickups in the
-- same order, verified by the real checks of src/app/render_check.lua
-- (palette purity, terrain placement, power-up and warning drawn). Returns
-- the settled arena state.
local function worst_state(checks)
  local rcm = require("src.app.render_check")
  local rc = rcm.new("scenario:worst_case")
  local arena_state = require("src.app.states.arena")
  local ctx = {
    stage = rc.replay.stage,
    players = rc.replay.players,
    rules = 2,
    flash = "full",
    debug_hud = false,
    post = {},
    entry = { carry = rc.replay.carry, item_kinds = rc.replay.item_kinds, seed = rc.replay.seed },
    read_stage = function(id)
      return assert(require("tools.art_review_sheet.rootfs").read(("levels/%02d.lua"):format(id)))
    end,
    quit = function() end,
    clock = os.clock,
  }
  local st = arena_state.new(ctx)
  st:enter()
  -- (rc.st is set by the first after_draw, as in the app: the first tick is idle)
  rc.draw_frame = function()
    S.capture(st)
  end
  local lg = love.graphics
  local tick = 0
  while not rc.done do
    tick = tick + 1
    assert(tick <= rc.total_ticks + 10, "review: the worst-case scenario did not settle")
    st:tick(rcm.frame(rc, tick))
    S.capture(st)
    if rcm.after_draw(rc, lg, st, S.arena_view.world_canvas()) then
      rc.done = true
    end
  end
  assert(#rc.problems == 0, "review: worst case: " .. table.concat(rc.problems, "; "))
  local S5 = rc.scenario.state
  checks[#checks + 1] = (
    "worst case settled at tick %d: shields=%d carriers=%d frozen_enemies=%d shovel_steel_cells=%d "
    .. "clock_left=%d shovel_left=%d; verified by the render-check frame checks (no problems)"
  ):format(
    st.world.tick,
    S5.shields or 0,
    S5.carriers or 0,
    S5.frozen or 0,
    S5.steel_cells or 0,
    S5.clock or 0,
    S5.shovel_left or 0
  )
  return st
end

local function worst_sheet(checks, lit)
  if not worst_cache then
    worst_cache = worst_state(checks)
  end
  local st = worst_cache
  st.post.lights, st.post.bloom = lit, lit
  local img = S.capture(st)
  local sh = sheet_mod.new(640, 360)
  sh:paste(img, 0, 0, 640, 360, 0, 0)
  return sh
end

function M.worst(checks)
  return worst_sheet(checks, true)
end

function M.worst_unlit(checks)
  return worst_sheet(checks, false)
end

M.SANDBOX = SANDBOX

return M
