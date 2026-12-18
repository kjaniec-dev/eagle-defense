-- Full-screen-state overlays of a G5 campaign (G5_PLAN §8.2): the stage
-- tally, game over and the provisional campaign-complete screen. Pure ui
-- functions: each takes the draw handle and PLAIN DATA (documented below)
-- that the arena state builds from the finished world and the session; they
-- read nothing else, so they cannot change the simulation. They are drawn
-- after the post blit (src/ui/hud.lua calls `overlays.draw` for
-- `st.overlay`), over the battlefield only: every box lies inside the
-- battlefield frame (x 164..476, y 24..336), never over the side panels.
-- All text goes through src/ui/widgets and src/ui/text (palette colours,
-- integer positions).
--
-- Data (every field is read only; `players` is 1 or 2; arrays are by slot):
--
--   tally    { kind = "tally",
--              stage = <id>,                       -- shown as STAGE 02
--              players = n,
--              rows = { [slot] = {
--                kills = { b, f, p, a },           -- basic, fast, power, armor
--                points = { b, f, p, a },          -- points per archetype
--                pickups = n, pickup_points = n,
--                stage_score = n, total_score = n } },
--              grenade = n,                        -- enemies destroyed by Grenades (0 pts)
--              ready = bool }                      -- the continue prompt shows
--   game_over { kind = "game_over",
--              reason = "hq_destroyed" | "players_out",
--              stage = <id reached>, players = n,
--              scores = { [slot] = n },
--              hint = nil | string }               -- default PRESS R TO RESTART
--   campaign_complete { kind = "campaign_complete",
--              players = n,
--              scores = { [slot] = n },
--              kills = { [slot] = { b, f, p, a } },  -- campaign totals
--              hint = nil | string }

local atlas = require("src.render.atlas")
local text = require("src.ui.text")
local widgets = require("src.ui.widgets")
local hud_faction = require("src.ui.faction")

local M = {}

local rect, label, value, value_right =
  widgets.rect, widgets.label, widgets.value, widgets.value_right
local value_center, pad = widgets.value_center, widgets.pad

-- The battlefield frame (canvas pixels): overlays stay inside it.
M.FIELD = { 164, 24, 312, 312 }

-- Overlay boxes { x, y, w, h } (canvas pixels).
M.BOX = {
  tally = { 168, 36, 304, 264 },
  game_over = { 188, 126, 264, 104 },
  campaign_complete = { 168, 60, 304, 216 },
}

M.REASON = {
  hq_destroyed = "HQ DESTROYED",
  players_out = "ALL TANKS LOST",
}

M.HINT_CONTINUE = "PRESS FIRE TO CONTINUE"
M.HINT_RESTART = "PRESS R TO RESTART"
M.GRENADE_LINE = "GRENADE KILLS x%d   0 PTS"

-- The four archetypes in HUD order, with their short names and the 24 px
-- unit sprite (config/presentation ENEMY_SPRITES) and variant they show.
M.ARCHETYPES = {
  { key = "basic", short = "BAS", sprite = "sentinel", variant = "enemy" },
  { key = "fast", short = "FST", sprite = "wasp", variant = "enemy" },
  { key = "power", short = "PWR", sprite = "hammer", variant = "enemy" },
  { key = "armor", short = "ARM", sprite = "bastion", variant = "s4" },
}

-- A framed box: coloured border, void, panel fill.
local function frame(lg, b, color)
  local x, y, w, h = b[1], b[2], b[3], b[4]
  rect(lg, color, x, y, w, h)
  rect(lg, "void", x + 1, y + 1, w - 2, h - 2)
  rect(lg, "asph1", x + 3, y + 3, w - 6, h - 6)
end

local function stage_text(id)
  return ("STAGE %s"):format(pad(id, 2))
end

-- Column geometry of the tally per player count: { x0, width } per slot.
-- Two players (G5 review): two 128 px columns with a 28 px gutter that holds
-- the vertical divider (x = M.tally_divider_x), so the right-aligned points
-- of player one never touch the unit sprites of player two.
function M.tally_columns(players)
  local b = M.BOX.tally
  if players == 1 then
    return { { b[1] + 52, 200 } }
  end
  return { { b[1] + 10, 128 }, { b[1] + 166, 128 } }
end

-- The x of the 2 px vertical divider between the two player columns (the
-- middle of the gutter), nil for one player.
function M.tally_divider_x(players)
  if players ~= 2 then
    return nil
  end
  local cols = M.tally_columns(2)
  return math.floor((cols[1][1] + cols[1][2] + cols[2][1]) / 2) - 1
end

local function unit(lg, a, x, y)
  lg.setColor(1, 1, 1, 1)
  lg.draw(atlas.image(), atlas.quad(a.sprite, a.variant, "up", 1), x, y)
end

-- The tally of a victory (G5_PLAN §8.2): per player four archetype rows
-- (unit sprite, kills, points), power-ups, the stage and total scores, and
-- the separate Grenade line. Three passes (rectangles, text, unit sprites)
-- keep the batch count low; nothing overlaps, so the order is not visible.
function M.tally(lg, data)
  local b = M.BOX.tally
  local cols = M.tally_columns(data.players)
  local y = b[2] + 32
  local py = y + 18 + 4 * 26 + 2
  frame(lg, b, "gold5")
  for slot, col in ipairs(cols) do
    widgets.divider(lg, col[1], py + 10, col[2], hud_faction[slot])
  end
  local dx = M.tally_divider_x(data.players)
  if dx then
    -- from the player names down to the totals
    rect(lg, "void", dx, y, 1, py + 40 - y)
    rect(lg, "asph3", dx + 1, y, 1, py + 40 - y)
  end
  local cx = b[1] + math.floor(b[3] / 2)
  value_center(lg, "STAGE CLEAR", cx, b[2] + 9, "big", "gold5")
  label(
    lg,
    stage_text(data.stage),
    cx - math.floor(text.width(stage_text(data.stage), "small") / 2),
    b[2] + 20
  )
  for slot, col in ipairs(cols) do
    local f = hud_faction[slot]
    local row = data.rows[slot]
    local x0, cw = col[1], col[2]
    value(lg, f.name, x0, y, "big", f.hi)
    label(lg, "KILLS", x0 + 30, y + 11, f.label)
    text.draw_right(lg, "PTS", x0 + cw, y + 11, "small", f.label, { role = "label" })
    for i = 1, #M.ARCHETYPES do
      local ry = y + 18 + (i - 1) * 26
      value(lg, "x" .. row.kills[i], x0 + 30, ry + 9, "big", "white")
      value_right(lg, tostring(row.points[i]), x0 + cw, ry + 9, "big", "white")
    end
    label(lg, "POWER-UPS x" .. row.pickups, x0, py + 1)
    value_right(lg, tostring(row.pickup_points), x0 + cw, py - 2, "big", "white")
    label(lg, "STAGE", x0, py + 17)
    value_right(lg, pad(row.stage_score, 6), x0 + cw, py + 14, "num", "white")
    label(lg, "TOTAL", x0, py + 31)
    value_right(lg, pad(row.total_score, 6), x0 + cw, py + 28, "num", f.hi)
  end
  local gy = b[2] + b[4] - 24
  local g = M.GRENADE_LINE:format(data.grenade or 0)
  label(lg, g, cx - math.floor(text.width(g, "small") / 2), gy)
  if data.ready then
    local hint = data.next_stage
        and ("FIRE TO DEPLOY / STAGE %02d / %s"):format(data.next_stage, data.next_chapter)
      or M.HINT_CONTINUE
    text.draw_center(lg, hint, cx, gy + 10, "small", "white", { role = "label" })
  end
  for _, col in ipairs(cols) do
    for i, a in ipairs(M.ARCHETYPES) do
      unit(lg, a, col[1], y + 18 + (i - 1) * 26)
    end
  end
  lg.setColor(1, 1, 1, 1)
end

-- Game over (G5_PLAN §8.2): the reason, the stage reached, the final scores.
function M.game_over(lg, data)
  local b = M.BOX.game_over
  frame(lg, b, "red")
  local cx = b[1] + math.floor(b[3] / 2)
  value_center(lg, "GAME OVER", cx, b[2] + 10, "big", "red")
  value_center(lg, M.REASON[data.reason] or "", cx, b[2] + 24, "big", "white")
  local sy = stage_text(data.stage) .. " REACHED"
  label(lg, sy, cx - math.floor(text.width(sy, "small") / 2), b[2] + 38)
  for slot = 1, data.players do
    local f = hud_faction[slot]
    local y = b[2] + 50 + (slot - 1) * 12
    label(lg, f.name, b[1] + 40, y + 1, f.label)
    value_right(lg, pad(data.scores[slot], 6), b[1] + b[3] - 40, y - 1, "num", f.hi)
  end
  text.draw_center(lg, data.hint or M.HINT_RESTART, cx, b[2] + b[4] - 14, "small", "white", {
    role = "label",
  })
  lg.setColor(1, 1, 1, 1)
end

-- Campaign complete (provisional, G5_PLAN §6.1): final scores and kills.
function M.campaign_complete(lg, data)
  local b = M.BOX.campaign_complete
  frame(lg, b, "gold5")
  local cx = b[1] + math.floor(b[3] / 2)
  value_center(lg, "CAMPAIGN COMPLETE", cx, b[2] + 10, "big", "gold5")
  label(lg, "PROVISIONAL", cx - math.floor(text.width("PROVISIONAL", "small") / 2), b[2] + 22)
  for slot = 1, data.players do
    local f = hud_faction[slot]
    local y = b[2] + 36 + (slot - 1) * 62
    local x0, w = b[1] + 12, b[3] - 24
    value(lg, f.name, x0, y, "big", f.hi)
    label(lg, "SCORE", x0, y + 14)
    value_right(lg, pad(data.scores[slot], 6), x0 + w, y + 11, "num", "white")
    for i, a in ipairs(M.ARCHETYPES) do
      local kx = x0 + (i - 1) * 70
      label(lg, a.short, kx, y + 28, f.label)
      value(lg, "x" .. data.kills[slot][i], kx + 20, y + 26, "big", "white")
    end
    widgets.divider(lg, x0, y + 42, w, f)
  end
  text.draw_center(lg, data.hint or M.HINT_RESTART, cx, b[2] + b[4] - 14, "small", "white", {
    role = "label",
  })
  lg.setColor(1, 1, 1, 1)
end

-- Draws the overlay `data.kind` names.
function M.draw(lg, data)
  M[data.kind](lg, data)
end

return M
