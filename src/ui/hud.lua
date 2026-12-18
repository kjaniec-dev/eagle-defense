-- Production arcade HUD (G3_PLAN §9; G3-D4, G3-D12; clarification C1). It
-- lives in src/ui (TECHNICAL_DESIGN §4) and follows the render dependency
-- rules: it reads the world and the presentation state and never writes
-- them (tools/check_render_purity.lua scans src/ui).
--
-- Drawn into screen.canvas after the post stack, so effects never cover it
-- (ART_DIRECTION §2.4). Every colour is a palette entry and every sprite is
-- drawn at integer pixels, so the frame stays palette-pure.
--
-- Two side panels (original layout, ART_DIRECTION §5): P1 left in gold, P2
-- right in teal. Live widgets show only data that exists today (G3-D4):
--   badge and name; portrait (the player's Lancer, live track frame) with
--   its status; power stars and level (F7); the shell type and loads (the
--   bullet limit and the shells in flight); shots, dummy hits, hits taken,
--   cells destroyed, the dummy hit rate (dummy hits / shots, R2-06); the
--   arena plate (name, environment derived from the arena's terrain, time)
--   and the field plate (bricks standing, steel standing, cancels).
-- Text has two tiers (R2-05): primary values (numbers, status, names) in
-- the brightest tones, and secondary labels (captions, counter names,
-- hints) in one dimmer tier that still reads at >= 4.5 : 1 WCAG contrast
-- on the panel and well backgrounds (tests/ui/hud_spec.lua). Every text
-- draw names its role (opts.role: "label", "value" or "decor").
-- Widgets for systems that do not exist yet (score, hi-score, lives) are
-- drawn only in HUD preview mode (--hud-preview), with fixture values, a
-- PREVIEW tag on each and a HUD PREVIEW banner; in live play they are
-- hidden. In a stage (G4_PLAN §8) the enemy reserve and the stage are live:
-- the left plate shows the stage (number, name, environment, time), the
-- right plate the enemy reserve (one pip per roster entry not yet begun),
-- the enemies on the field and the destroyed count; the hit counters count
-- enemy hits. The result overlay (STAGE CLEAR / HQ DESTROYED, R restart)
-- covers the battlefield once the stage has an outcome.
-- The debug strip (key help, tick, level, tuning and replay messages) is a
-- separate layer under the battlefield, hidden with F9 or --debug-hud=off;
-- the F5 tuning editor is a debug overlay that may cover the right panel.

local atlas = require("src.render.atlas")
local progress_fx = require("src.render.progress_fx")
local anim = require("src.render.anim")
local text = require("src.ui.text")
local widgets = require("src.ui.widgets")
local faction = require("src.ui.faction")
local overlays = require("src.ui.overlays")
local terrain = require("src.sim.terrain")
local rules_mod = require("src.sim.rules")

local M = {}

M.PANEL_W = 156
M.PANELS = {
  { slot = 1, x = 4, y = 4, w = 156, h = 352 },
  { slot = 2, x = 480, y = 4, w = 156, h = 352 },
}

M.FACTION = faction

-- Panel-local widget boxes { name, x, y, w, h } (live widgets always;
-- preview widgets only in preview mode). The layout test measures the
-- largest empty rectangle inside the panel from these boxes (advisory, C1).
M.LIVE = {
  { "header", 6, 8, 144, 16 },
  { "portrait", 6, 30, 48, 48 },
  { "status", 60, 30, 90, 16 },
  { "power", 60, 50, 90, 28 },
  { "shell", 6, 86, 144, 32 },
  { "shots", 6, 126, 144, 18 },
  { "hits", 6, 146, 144, 18 },
  { "taken", 6, 166, 144, 18 },
  { "cells", 6, 186, 144, 18 },
  { "accuracy", 6, 206, 144, 14 },
  { "plate", 6, 230, 144, 70 },
  { "footer", 6, 308, 144, 38 },
}
-- Rules-2 player widgets (G5_PLAN §8.1): they replace the arena counters
-- (shots .. accuracy) below the shell block.
M.LIVE2 = {
  { "score", 6, 126, 144, 26 },
  { "lives", 6, 158, 144, 16 },
  { "effects", 6, 178, 144, 16 },
  { "kills", 6, 198, 144, 24 },
}
M.PREVIEW = {
  { "score", 6, 230, 144, 40 },
  { "lives", 6, 274, 144, 26 },
  { "reserve", 6, 308, 144, 38 },
}

M.LABEL = widgets.LABEL

-- Environment label from the terrain the arena was loaded with (R2-06;
-- presentation state `terrain_at_load`, so destruction never changes it).
-- The first entry with any of its terrain types present wins. Classic
-- Brick (GAME_DESIGN §5) is the only environment whose terrain art exists
-- today; an arena of the G1 test blocks (X) only is a block yard.
M.ENVIRONMENTS = {
  { label = "CLASSIC BRICK", terrain = { "brick", "steel", "water", "forest", "ice" } },
  { label = "BLOCK YARD", terrain = { "block" } },
}
M.OPEN_GROUND = "OPEN GROUND"

-- The accuracy row measures hits on dummies per shot, not campaign combat
-- accuracy, and says so (R2-06). In a stage the targets are enemies.
M.ACCURACY_LABEL = "DUMMY HIT %"
M.STAGE_ACCURACY_LABEL = "ENEMY HIT %"

-- Result overlay texts (G4_PLAN §8).
M.RESULT = {
  victory = { title = "STAGE CLEAR", color = "gold5" },
  defeat = { title = "HQ DESTROYED", color = "red" },
}
M.RESULT_HINT = "PRESS R TO RESTART"

-- Live stage numbers from the world (G4): the reserve is every roster entry
-- whose marker has not begun yet.
function M.stage_numbers(w)
  local sp = w.spawner
  local on_field = 0
  for _, t in ipairs(w.tanks) do
    if t.kind == "enemy" then
      on_field = on_field + 1
    end
  end
  return {
    reserve = #sp.roster - (sp.next - 1),
    total = #sp.roster,
    on_field = on_field,
    destroyed = sp.destroyed,
  }
end

-- A stage names its environment by its metadata (G7_PLAN §2.6).
M.ENV_LABELS = {
  classic = "CLASSIC BRICK",
  countryside = "COUNTRYSIDE",
  industrial = "INDUSTRIAL",
  winter = "WINTER",
  stronghold = "STRONGHOLD",
}

-- The plate label: the environment `env` of a stage, else (arenas) the
-- terrain the field was loaded with.
function M.environment_label(env, census)
  return env and M.ENV_LABELS[env] or M.environment(census)
end

function M.environment(census)
  for _, e in ipairs(M.ENVIRONMENTS) do
    for _, name in ipairs(e.terrain) do
      if (census[name] or 0) > 0 then
        return e.label
      end
    end
  end
  return M.OPEN_GROUND
end

-- Dummy hit rate in whole percent (R2-06): hits on dummies (presentation
-- stats, tank_hit on a non-player tank) per shot fired; 0 before the first
-- shot, rounded half up, clamped to 0..100.
function M.accuracy(shots, hits)
  if shots <= 0 then
    return 0
  end
  return math.max(0, math.min(100, math.floor(hits * 100 / shots + 0.5)))
end

local box = widgets.box
M.box = box
local rect = widgets.rect
local label = widgets.label
local value = widgets.value
local value_right = widgets.value_right
local ui = widgets.ui
local well = widgets.well
local divider = widgets.divider
local pad = widgets.pad
M.pad = pad

-- The panel frame: a bevelled steel slab with a faction stripe on top.
local function frame(lg, p, f)
  local x, y, w, h = p.x, p.y, p.w, p.h
  rect(lg, "void", x - 1, y - 1, w + 2, h + 2)
  rect(lg, "metal3", x, y, w, h)
  rect(lg, "metal4", x, y, w - 1, 1)
  rect(lg, "metal4", x, y, 1, h - 1)
  rect(lg, "asph1", x + 2, y + 2, w - 4, h - 4)
  rect(lg, "ink", x + 2, y + h - 3, w - 4, 1)
  rect(lg, "asph2", x + 2, y + 2, w - 4, 1)
  -- faction stripe
  rect(lg, f.lo, x + 2, y + 2, w - 4, 2)
  rect(lg, f.hi, x + 2, y + 2, w - 4, 1)
  -- corner rivets
  for _, c in ipairs({ { 4, 6 }, { w - 6, 6 }, { 4, h - 6 }, { w - 6, h - 6 } }) do
    rect(lg, "metal5", x + c[1], y + c[2], 1, 1)
    rect(lg, "void", x + c[1] + 1, y + c[2] + 1, 1, 1)
  end
end

-- Counts the standing cells of a terrain type (read only).
local function count_cells(cells, code)
  local n = 0
  for i = 1, #cells do
    if cells[i] == code then
      n = n + 1
    end
  end
  return n
end

local function shell_kind(w, t)
  local tu = w.tuning
  if t.level >= tu.steel_break_level then
    return "power", "POWER"
  elseif t.level >= tu.fast_bullet_level then
    return "fast", "FAST"
  end
  return "player", "STANDARD"
end

local draw_prog_block

-- `pp` (optional): the player's rules-2 progression entry (world.prog.players
-- [slot]); with it the arena counters give way to score, lives, the effect
-- row and the kills (G5_PLAN §8.1). `t` is the player's tank, or a stand-in
-- for a player that is out and has no tank.
local function draw_player(lg, st, p, t, f, pp)
  local w, pr = st.world, st.pres
  local x0, y0 = p.x, p.y
  -- header
  ui(lg, "badge", f.badge, x0 + 6, y0 + 9)
  value(lg, f.name, x0 + 40, y0 + 12, "big", f.hi)
  -- portrait
  local b = box(M.LIVE, "portrait")
  local px, py = x0 + b[2], y0 + b[3]
  well(lg, px, py, 48, 48)
  for gy = py + 4, py + 44, 4 do
    rect(lg, "asph1", px + 2, gy, 44, 1)
  end
  rect(lg, f.deep, px + 2, py + 2, 44, 1)
  rect(lg, f.dim, px + 2, py + 45, 44, 1)
  local blocked = pr.fx.blocked[t.id]
  if t.present then
    local s = atlas.sprite("lancer")
    local frame_i = anim.track_frame(pr.anim, t.id, s.frames)
    lg.setColor(1, 1, 1, 1)
    lg.draw(
      atlas.image(atlas.FX),
      atlas.quad("shadow_lancer", "up", "up", (px + py + 2) % 2 + 1, atlas.FX),
      px + 14,
      py + 14
    )
    lg.draw(atlas.image(), atlas.quad("lancer", f.badge, "up", frame_i), px + 12, py + 12)
  else
    text.draw(lg, "...", px + 16, py + 20, "big", f.dim, { role = "decor" })
  end
  -- status
  local status, scol = "READY", f.hi
  if pp and pp.out then
    -- white on a red plate: a primary value stays brighter than the labels
    rect(lg, "red", x0 + 58, y0 + 36, text.width("OUT", "big") + 4, 11)
    status, scol = "OUT", "white"
  elseif rules_mod.has_stun(w.rules) and t.present and (t.stun or 0) > 0 then
    -- G6: a stunned tank is not READY (the effect row shows the draining bar)
    status, scol = "STUNNED", "ice3"
  elseif blocked then
    status, scol = "BLOCKED", "orange"
  elseif not t.present then
    status, scol = "RESPAWN", "foam"
  end
  label(lg, "STATUS", x0 + 60, y0 + 31)
  value(lg, status, x0 + 60, y0 + 38, "big", scol)
  -- power stars (bound to the existing player level, F7)
  label(lg, "POWER", x0 + 60, y0 + 51)
  for i = 1, 3 do
    ui(lg, "star", t.level >= i and f.star or "off", x0 + 60 + (i - 1) * 12, y0 + 58)
  end
  label(lg, "LEVEL " .. t.level, x0 + 100, y0 + 60, f.label)
  label(lg, ("LIMIT %d"):format(w.tuning.bullet_limit[t.level + 1]), x0 + 100, y0 + 68)
  divider(lg, x0 + 6, y0 + 81, 144, f)
  -- shell type and loads: limit pips, filled for shells ready to fire
  local kind, kind_name = shell_kind(w, t)
  label(lg, "SHELL", x0 + 6, y0 + 87)
  ui(lg, "shell", kind, x0 + 6, y0 + 95)
  value(lg, kind_name, x0 + 18, y0 + 96, "big", "steel5")
  local limit = w.tuning.bullet_limit[t.level + 1]
  local flying = 0
  for _, bl in ipairs(w.bullets) do
    if bl.owner == t.id then
      flying = flying + 1
    end
  end
  label(lg, "LOADS", x0 + 100, y0 + 87)
  for i = 1, limit do
    local lx = x0 + 100 + (i - 1) * 10
    well(lg, lx, y0 + 95, 8, 10)
    if i <= limit - flying then
      rect(lg, f.lo, lx + 2, y0 + 97, 4, 6)
      rect(lg, f.hi, lx + 2, y0 + 97, 4, 1)
    end
  end
  divider(lg, x0 + 6, y0 + 120, 144, f)
  if pp then
    draw_prog_block(lg, st, p, t, f, pp)
    return
  end
  -- counters
  local s = pr.stats[t.id] or { shots = 0, hits = 0, cells = 0 }
  local stage = w.mode == "campaign"
  local rows = {
    { "shots", "shell", "player", "SHOTS", s.shots },
    { "hits", "icon", "target", stage and "ENEMY HITS" or "DUMMY HITS", s.hits },
    { "taken", "icon", "dent", "HITS TAKEN", t.hits },
    { "cells", "icon", "brick", "CELLS DESTROYED", s.cells },
  }
  for _, r in ipairs(rows) do
    local rb = box(M.LIVE, r[1])
    local ry = y0 + rb[3]
    ui(lg, r[2], r[3], x0 + 6, ry + 1)
    label(lg, r[4], x0 + 19, ry + 3)
    value_right(lg, pad(r[5], 4), x0 + 150, ry, "num", "white")
  end
  -- the dummy hit rate: DUMMY HITS / SHOTS (R2-06)
  local acc = M.accuracy(s.shots, s.hits)
  local ab = box(M.LIVE, "accuracy")
  label(lg, stage and M.STAGE_ACCURACY_LABEL or M.ACCURACY_LABEL, x0 + 19, y0 + ab[3] + 3)
  local bar_x, bar_w = x0 + 66, 54
  well(lg, bar_x, y0 + ab[3] + 2, bar_w + 2, 7)
  rect(lg, f.lo, bar_x + 1, y0 + ab[3] + 3, math.floor(bar_w * acc / 100), 5)
  rect(lg, f.hi, bar_x + 1, y0 + ab[3] + 3, math.floor(bar_w * acc / 100), 1)
  text.draw_right(lg, acc .. "%", x0 + 150, y0 + ab[3] + 3, "small", "white", { role = "value" })
  divider(lg, x0 + 6, y0 + 224, 144, f)
end

-- Effect icons (items atlas) are deferred to the end of the HUD and drawn in
-- one run, so their texture switches cost one batch instead of one each
-- (G5_PLAN §12: LÖVE batches consecutive draws of one texture; the HUD is
-- about 30 of the 100 draw calls). A fixed pool: nothing is allocated per
-- frame.
local icons = {}
local icon_count = 0

local function defer_icon(variant, x, y)
  icon_count = icon_count + 1
  local e = icons[icon_count]
  if not e then
    e = {}
    icons[icon_count] = e
  end
  e.variant, e.x, e.y = variant, x, y
end

local function flush_icons(lg)
  for i = 1, icon_count do
    local e = icons[i]
    ui(lg, "hud_effect", e.variant, e.x, e.y, atlas.ITEMS)
  end
  icon_count = 0
end

-- Rules-2 player block (G5_PLAN §8.1), panel-local boxes M.LIVE2: score (six
-- digits, the next extra life), lives (icon and xN, OUT when eliminated),
-- the effect row (helmet icon and a bar of tank.shield out of helmet_ticks)
-- and the four stage kill counts by archetype. Drawn in three passes (every
-- rectangle, then every ui-atlas sprite and glyph, then the deferred items
-- icons) to keep the batch count low; nothing overlaps, so the order does
-- not change what is seen.
draw_prog_block = function(lg, st, p, t, f, pp)
  local w = st.world
  local x0, y0 = p.x, p.y
  local sb, lb = box(M.LIVE2, "score"), box(M.LIVE2, "lives")
  local eb, kb = box(M.LIVE2, "effects"), box(M.LIVE2, "kills")
  local sx, sy = x0 + sb[2], y0 + sb[3]
  local lx, ly = x0 + lb[2], y0 + lb[3]
  local ex, ey = x0 + eb[2], y0 + eb[3]
  local kx0, ky = x0 + kb[2], y0 + kb[3]
  local shield = t.shield or 0
  -- G6 (rules 3): the friendly-fire stun takes the effect row while it runs
  -- (the ice ramp, the same bar), the helmet shows again afterwards
  local stun = rules_mod.has_stun(w.rules) and t.stun or 0
  -- pass 1: rectangles
  well(lg, sx, sy, sb[4], sb[5])
  if stun > 0 then
    widgets.bar(lg, ex + 14, ey + 4, 84, 8, stun / w.tuning.stun_ticks, "ice2", "ice3")
  else
    widgets.bar(lg, ex + 14, ey + 4, 84, 8, shield / w.tuning.helmet_ticks, f.lo, f.hi)
  end
  well(lg, kx0, ky, kb[4], kb[5])
  divider(lg, x0 + 6, y0 + 224, 144, f)
  if pp.out then
    rect(lg, "red", lx + 44, ly + 2, text.width("OUT", "big") + 4, 11)
  end
  -- pass 2: ui atlas
  label(lg, "SCORE", sx + 6, sy + 4)
  label(lg, ("1UP AT %d"):format(pp.next_extra), sx + 6, sy + 14, f.label)
  value_right(lg, pad(pp.score, 6), sx + sb[4] - 6, sy + 8, "num", "white")
  label(lg, "LIVES", lx, ly + 5)
  if pp.out then
    value(lg, "OUT", lx + 46, ly + 4, "big", "white")
  else
    ui(lg, "icon", "life_" .. f.badge, lx + 44, ly + 3)
    value(lg, "x" .. pp.lives, lx + 56, ly + 4, "big", "white")
  end
  label(lg, stun > 0 and "STUN" or "SHIELD", ex + 102, ey + 6)
  for i, a in ipairs(overlays.ARCHETYPES) do
    local kx = kx0 + 4 + (i - 1) * 35
    label(lg, a.short, kx, ky + 4, f.label)
    value(lg, pad(pp.stage_kills[i], 2), kx, ky + 12, "big", "white")
  end
  -- pass 3: the helmet icon, with the other items icons at the end of the HUD
  if shield > 0 and stun == 0 then
    defer_icon("helmet", ex, ey + 3)
  end
end

local function minutes(ticks)
  local s = math.floor(ticks / 60)
  return ("%02d:%02d"):format(math.floor(s / 60) % 100, s % 60)
end

-- The global effect bars of a rules-2 stage plate (G5_PLAN §8.1): the Clock
-- (ice) and the Shovel (steel; it flashes in its last shovel_warning_ticks,
-- progress_fx.shovel_bar_color, honouring the flash mode: full white/orange,
-- reduced orange/red, off a steady orange). Fills derive from the sim
-- counters prog.clock and prog.shovel.left only. The bars (rectangles) are
-- drawn first so the plate's text and icons follow them in their own runs.
local function draw_effect_bars(lg, st, bx, by)
  local w = st.world
  local prog, tu = w.prog, w.tuning
  local flash = st.flash or "full"
  widgets.bar(lg, bx + 18, by + 1, 88, 7, prog.clock / tu.clock_ticks, "ice2", "ice3")
  local left = prog.shovel.left
  local color = progress_fx.shovel_bar_color(left, tu.shovel_warning_ticks, w.tick, flash)
  widgets.bar(lg, bx + 18, by + 13, 88, 7, left / tu.shovel_ticks, color, nil)
  if prog.clock > 0 then
    defer_icon("clock", bx + 6, by)
  end
  if left > 0 then
    defer_icon("shovel", bx + 6, by + 12)
  end
end

local function draw_effect_labels(lg, bx, by, bw)
  label(lg, "CLOCK", bx + bw - 6 - text.width("CLOCK", "small"), by + 2)
  label(lg, "SHOVEL", bx + bw - 6 - text.width("SHOVEL", "small"), by + 14)
end

-- Left plate: the arena; right plate: the field state. Footers: time and
-- controls of each player (the real bindings, not debug keys).
local function draw_plates(lg, st, p, slot, f)
  local w = st.world
  local x0, y0 = p.x, p.y
  local b = box(M.LIVE, "plate")
  local bx, by = x0 + b[2], y0 + b[3]
  well(lg, bx, by, b[4], b[5])
  if w.prog and w.mode == "campaign" and slot == 1 then
    draw_effect_bars(lg, st, bx, by + 42) -- rectangles first (batching)
  end
  if w.mode == "campaign" and slot == 1 then
    -- the live stage plate (G4)
    ui(lg, "icon", "flag", bx + 6, by + 6)
    label(lg, "STAGE", bx + 18, by + 8)
    value_right(lg, pad(w.stage, 2), bx + b[4] - 6, by + 5, "num", "white")
    value(lg, st.stage_name or "", bx + 6, by + 20, "big", "white")
    label(lg, M.environment_label(st.env, st.pres.terrain_at_load), bx + 6, by + 32, f.label)
    if w.prog then
      -- G5: the global effect bars (drawn above) replace the time and the
      -- player count
      draw_effect_labels(lg, bx, by + 42, b[4])
    else
      label(lg, "TIME", bx + 6, by + 46)
      value_right(lg, minutes(w.tick), bx + b[4] - 6, by + 43, "num", "white")
      label(lg, w.players == 2 and "2 PLAYERS" or "1 PLAYER", bx + 6, by + 58)
    end
  elseif w.mode == "campaign" then
    -- the live enemy reserve (G4)
    local n = M.stage_numbers(w)
    label(lg, "ENEMY RESERVE", bx + 6, by + 6)
    for i = 1, n.total do
      local cx = bx + 6 + ((i - 1) % 10) * 7
      local cy = by + 15 + math.floor((i - 1) / 10) * 8
      rect(lg, i <= n.reserve and "steel4" or "asph3", cx, cy, 5, 6)
      rect(lg, i <= n.reserve and "steel5" or "asph4", cx, cy, 5, 1)
    end
    text.draw_right(
      lg,
      n.reserve .. "/" .. n.total,
      bx + b[4] - 6,
      by + 19,
      "big",
      "white",
      { role = "value" }
    )
    label(lg, "ON FIELD", bx + 6, by + 40)
    value_right(lg, pad(n.on_field, 2), bx + b[4] - 6, by + 37, "num", "white")
    label(lg, "DESTROYED", bx + 6, by + 56)
    value_right(lg, pad(n.destroyed, 2), bx + b[4] - 6, by + 53, "num", "white")
  elseif slot == 1 then
    label(lg, "ARENA", bx + 6, by + 6)
    value(lg, st.title or "ARENA", bx + 6, by + 14, "big", "white")
    label(lg, M.environment(st.pres.terrain_at_load), bx + 6, by + 26, f.label)
    ui(lg, "icon", "flag", bx + 6, by + 38)
    label(lg, "TIME", bx + 18, by + 40)
    value_right(lg, minutes(w.tick), bx + b[4] - 6, by + 37, "num", "white")
    label(lg, "TRAINING GROUND", bx + 6, by + 56)
  else
    label(lg, "FIELD", bx + 6, by + 6)
    local rows = {
      { "brick", "BRICK STANDING", count_cells(w.cells, terrain.CODE.brick) },
      { "dent", "STEEL STANDING", count_cells(w.cells, terrain.CODE.steel) },
      { "clash", "SHELLS CANCELLED", st.counts and st.counts.cancels or 0 },
    }
    for i, r in ipairs(rows) do
      local ry = by + 14 + (i - 1) * 18
      ui(lg, "icon", r[1], bx + 6, ry)
      label(lg, r[2], bx + 18, ry + 2)
      value_right(lg, pad(r[3], 4), bx + b[4] - 6, ry, "num", "white")
    end
  end
  local fb = box(M.LIVE, "footer")
  local fx, fy = x0 + fb[2], y0 + fb[3]
  label(lg, "CONTROLS", fx, fy)
  if st.controls then
    local keys = st.controls.keyboard[slot]
    local move = table.concat({ keys.up[1], keys.left[1], keys.down[1], keys.right[1] }, " ")
    local line = "MOVE  " .. move
    if text.width(line, "small") > 144 then
      line = "MOVE  CUSTOM KEYS"
    end
    label(lg, line, fx, fy + 10, f.label)
    label(lg, "FIRE  " .. keys.fire[1], fx, fy + 18, f.label)
    if st.pad_owners[slot] then
      local pad_bindings = st.controls.gamepad[slot]
      local hint = "PAD FIRE " .. pad_bindings.fire[1] .. " / PAUSE " .. pad_bindings.pause[1]
      label(lg, text.width(hint, "small") <= 144 and hint or "GAMEPAD ASSIGNED", fx, fy + 26)
    else
      label(lg, "PAUSE " .. keys.pause[1], fx, fy + 26)
    end
    return
  elseif slot == 1 then
    label(lg, "MOVE  W A S D", fx, fy + 10, f.label)
    label(lg, "FIRE  SPACE", fx, fy + 18, f.label)
  else
    label(lg, "MOVE  ARROWS", fx, fy + 10, f.label)
    label(lg, "FIRE  RIGHT CTRL", fx, fy + 18, f.label)
  end
  label(lg, "OR GAMEPAD " .. slot, fx, fy + 26)
end

-- Preview widgets (fixture values; never live data, G3-D4).
M.FIXTURE = {
  { score = 12400, lives = 3 },
  { score = 8350, lives = 2 },
  hi = 50000,
  reserve = 14,
  reserve_max = 20,
  stage = 7,
  environment = "CLASSIC BRICK", -- a campaign stage's environment (fixture)
}

local function tag(lg, x, y)
  rect(lg, "orange", x, y, 33, 7)
  label(lg, "PREVIEW", x + 3, y + 1, "void")
end

local function draw_preview(lg, p, slot, f)
  local x0, y0 = p.x, p.y
  local fix = M.FIXTURE[slot]
  -- cover the live plate area with the preview widgets
  rect(lg, "asph1", x0 + 4, y0 + 228, 148, 120)
  local sb = box(M.PREVIEW, "score")
  local sx, sy = x0 + sb[2], y0 + sb[3]
  well(lg, sx, sy, sb[4], sb[5])
  tag(lg, sx + sb[4] - 35, sy + 2)
  label(lg, "SCORE", sx + 6, sy + 4)
  value(lg, pad(fix.score, 6), sx + 6, sy + 12, "num", "white")
  label(lg, "HI " .. pad(M.FIXTURE.hi, 6), sx + 6, sy + 26, f.label)
  local lb = box(M.PREVIEW, "lives")
  local lx, ly = x0 + lb[2], y0 + lb[3]
  well(lg, lx, ly, lb[4], lb[5])
  tag(lg, lx + lb[4] - 35, ly + 2)
  label(lg, "LIVES", lx + 6, ly + 4)
  for i = 1, fix.lives do
    ui(lg, "icon", slot == 1 and "life_p1" or "life_p2", lx + 6 + (i - 1) * 11, ly + 13)
  end
  text.draw(lg, "x" .. fix.lives, lx + 6 + fix.lives * 11 + 2, ly + 14, "big", "white", {
    role = "value",
  })
  local rb = box(M.PREVIEW, "reserve")
  local rx, ry = x0 + rb[2], y0 + rb[3]
  well(lg, rx, ry, rb[4], rb[5])
  tag(lg, rx + rb[4] - 35, ry + 2)
  if slot == 1 then
    ui(lg, "icon", "flag", rx + 6, ry + 12)
    label(lg, "STAGE", rx + 6, ry + 4)
    value(lg, pad(M.FIXTURE.stage, 2), rx + 18, ry + 12, "num", "white")
    label(lg, M.FIXTURE.environment, rx + 6, ry + 26, f.label)
  else
    label(lg, "ENEMY RESERVE", rx + 6, ry + 4)
    for i = 1, M.FIXTURE.reserve_max do
      local cx = rx + 6 + ((i - 1) % 10) * 7
      local cy = ry + 13 + math.floor((i - 1) / 10) * 8
      rect(lg, i <= M.FIXTURE.reserve and "steel4" or "asph3", cx, cy, 5, 6)
      rect(lg, i <= M.FIXTURE.reserve and "steel5" or "asph4", cx, cy, 5, 1)
    end
    text.draw_right(
      lg,
      M.FIXTURE.reserve .. "/" .. M.FIXTURE.reserve_max,
      rx + rb[4] - 6,
      ry + 17,
      "big",
      "white",
      { role = "value" }
    )
  end
end

function M.draw(lg, st)
  local prog = st.world.prog -- rules-2 stage (G5); nil in arenas and rules-1 stages
  for _, p in ipairs(M.PANELS) do
    local f = M.FACTION[p.slot]
    frame(lg, p, f)
    local t
    for _, tk in ipairs(st.world.tanks) do
      if tk.kind == "player" and tk.slot == p.slot then
        t = tk
      end
    end
    local pp = prog and prog.players[p.slot]
    if not t and pp then
      -- a player that is out has no tank: a stand-in shows OUT
      t = { id = p.slot, kind = "player", slot = p.slot, present = false, level = 0, hits = 0 }
    end
    if t then
      draw_player(lg, st, p, t, f, pp)
    end
    draw_plates(lg, st, p, p.slot, f)
    if st.hud_preview and not prog then
      draw_preview(lg, p, p.slot, f)
    end
  end
  if st.hud_preview and not prog then
    rect(lg, "orange", 232, 6, 176, 13)
    rect(lg, "void", 233, 7, 174, 11)
    text.draw(lg, "HUD PREVIEW - FIXTURE DATA", 242, 9, "big", "orange", { role = "value" })
  end
  flush_icons(lg)
  if st.overlay then
    overlays.draw(lg, st.overlay) -- G5: tally, game over, campaign complete
  elseif st.world.outcome then
    M.draw_result(lg, st.world.outcome)
  end
  lg.setColor(1, 1, 1, 1)
end

-- The result overlay box (canvas pixels), centred on the battlefield.
M.RESULT_BOX = { 220, 156, 200, 48 }

-- The result overlay of a stage outcome (G4_PLAN §8): drawn after post, over
-- the battlefield centre, never over the side panels.
function M.draw_result(lg, outcome)
  local r = M.RESULT[outcome]
  local x, y, w, h = M.RESULT_BOX[1], M.RESULT_BOX[2], M.RESULT_BOX[3], M.RESULT_BOX[4]
  rect(lg, r.color, x, y, w, h)
  rect(lg, "void", x + 1, y + 1, w - 2, h - 2)
  rect(lg, "asph1", x + 3, y + 3, w - 6, h - 6)
  text.draw_center(lg, r.title, x + math.floor(w / 2), y + 12, "big", r.color, { role = "value" })
  text.draw_center(lg, M.RESULT_HINT, x + math.floor(w / 2), y + 30, "small", "white", {
    role = "label",
  })
end

-- Controller notices (G6) in the debug strip: several can arrive in one tick,
-- the strip is 312 px wide. Important feedback first (a lost pad, a join, a
-- ready/back pad), then the hints; as many as fit are shown in that order and
-- "+N" counts the rest. Stable: equal priorities keep their arrival order.
M.NOTICE_W = 308
local NOTICE_RANK = {
  { "LOST", 1 },
  { "JOINED", 2 },
  { "READY", 3 },
  { "BACK", 3 },
  { "UNSUPPORTED", 4 },
  { "SPARE", 5 },
  { "NEUTRAL", 6 },
}
local function notice_rank(s)
  for _, r in ipairs(NOTICE_RANK) do
    if s:find(r[1], 1, true) then
      return r[2]
    end
  end
  return 7
end

function M.fit_notices(notes, max_w)
  max_w = max_w or M.NOTICE_W
  local order = {}
  for i, s in ipairs(notes) do
    order[i] = { s = s, rank = notice_rank(s), i = i }
  end
  table.sort(order, function(a, b)
    if a.rank ~= b.rank then
      return a.rank < b.rank
    end
    return a.i < b.i
  end)
  -- the longest prefix of the ordered notices that fits together with its "+N"
  local best = ""
  for n = 1, #order do
    local parts = {}
    for k = 1, n do
      parts[k] = order[k].s
    end
    local line = table.concat(parts, "  ")
    if n < #order then
      line = line .. " +" .. (#order - n)
    end
    if n == 1 or text.width(line, "small") <= max_w then
      best = line
    else
      break
    end
  end
  return best
end

-- Debug strip (separate from the production HUD): key help, tick, level,
-- flash mode, tuning and replay messages, under the battlefield.
function M.draw_debug(lg, st)
  local w = st.world
  if st.controls and st.debug_strip == false then
    local notice = st.pad_status
    local message = st.save_status and st.save_status.text
      or notice and M.fit_notices(notice.notes)
      or st.audio_status
    if message then
      widgets.value_center(lg, message, 320, 342, "small", "gold5")
    end
  elseif st.debug_strip ~= false then
    rect(lg, "void", 164, 340, 312, 18)
    if st.pad_status then
      -- a controller notice (G6) takes the key-help row while it lasts
      local line = st.pad_status.notes and M.fit_notices(st.pad_status.notes) or st.pad_status.text
      text.draw(lg, line, 166, 342, "small", "gold5")
    elseif st.audio_status then
      text.draw(lg, st.audio_status, 166, 342, "small", "gold5")
    else
      text.draw(
        lg,
        "F2 RESTART F5 TUNE F6 ARENA F7 LEVEL F8 SAVE F9 STRIP F10 FLASH",
        166,
        342,
        "small",
        "metal4"
      )
    end
    local line = ("TICK %d  LEVEL %d (F7)  FLASH %s"):format(
      w.tick,
      w.player_level,
      (st.flash or "full"):upper()
    )
    local x = text.draw(lg, line, 166, 350, "small", "gold4")
    if st.env_override then
      -- the --env dev override (G7): the plate shows it, this marks it as such
      x = text.draw(lg, "  ENV " .. st.env_override:upper() .. "*", x, 350, "small", "gold5")
    end
    if st.modified then
      x = text.draw(lg, "  TUNING MODIFIED", x, 350, "small", "red")
    end
    if st.save_status then
      text.draw(
        lg,
        "  " .. st.save_status.text,
        x,
        350,
        "small",
        st.save_status.ok and "gold5" or "red"
      )
    end
  end
  if st.edit and st.edit.open then
    local x0 = 476
    rect(lg, "void", x0, 0, 164, 360)
    text.draw(lg, "TUNING (DEBUG COPY)", x0 + 4, 6, "small", "gold5")
    text.draw(lg, "[ ] SELECT  - = ADJUST", x0 + 4, 14, "small", "metal5")
    text.draw(lg, "BACKSPACE RESET", x0 + 4, 22, "small", "metal5")
    for i, row in ipairs(st.edit:rows()) do
      local col = row.selected and "gold5" or (row.changed and "red" or "metal5")
      text.draw(
        lg,
        ("%s %s"):format(row.label, tostring(row.value)),
        x0 + 4,
        34 + (i - 1) * 8,
        "small",
        col
      )
    end
  end
  lg.setColor(1, 1, 1, 1)
end

function M.reset() end

return M
