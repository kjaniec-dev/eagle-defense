-- Product interface at the same 640 x 360 canvas resolution as the battle.
local atlas = require("src.render.atlas")
local text = require("src.ui.text")
local widgets = require("src.ui.widgets")
local config = require("config.campaign")
local reasons = require("src.ui.overlays").REASON
local faction = require("src.ui.faction")
local M = {}
local rect = widgets.rect

local function word(lg, copy, x, y, color, size)
  if size and size > 1 then
    lg.push()
    lg.translate(x, y)
    lg.scale(size, size)
    text.draw(lg, copy, 0, 0, "big", color)
    lg.pop()
  else
    text.draw(lg, copy, x, y, "big", color)
  end
end

local function right(lg, copy, x, y, color)
  text.draw_right(lg, copy, x, y, "big", color)
end

local function sprite(lg, name, variant, x, y, size)
  lg.setColor(1, 1, 1, 1)
  lg.draw(atlas.image(), atlas.quad(name, variant, "up", 1), x, y, 0, size, size)
end

local function frame(lg, x, y, w, h, color)
  rect(lg, "ink", x, y, w, h)
  rect(lg, "asph2", x, y + 3, w, 1)
  rect(lg, "asph3", x, y + h - 1, w, 1)
  rect(lg, "asph3", x + w - 1, y + 3, 1, h - 3)
  rect(lg, color, x, y, 36, 3)
end

local function background(lg)
  rect(lg, "void", 0, 0, 640, 360)
  rect(lg, "ink", 16, 16, 608, 328)
  for y = 32, 320, 24 do
    for x = 32, 606, 24 do
      rect(lg, "asph2", x, y, 1, 1)
    end
  end
  for i = 0, 4 do
    rect(lg, "asph2", 16 + i * 6, 16, 4, 2)
    rect(lg, "asph2", 620 - i * 6, 342, 4, 2)
  end
  rect(lg, "asph2", 46, 322, 548, 1)
end

local function bindings_hint(lg, model, x, y)
  local source = model.source == "gamepad" and "D-PAD / STICK     A SELECT     B BACK"
    or "ARROWS MOVE     ENTER SELECT     ESC BACK"
  word(lg, source, x, y, "metal5")
end

local function arrow(lg, x, y, direction, color)
  for dy = -2, 2 do
    rect(lg, color, x + direction * (2 - math.abs(dy)), y + dy, 1, 1)
  end
end

local function row(lg, data, selected, x, y, w, h)
  local color = data.disabled and "metal4" or selected and "gold5" or "white"
  rect(lg, selected and not data.disabled and "asph3" or "asph1", x, y, w, h)
  local big = h >= 24 and not data.value
  local base = y + math.floor((h - (big and 14 or 7)) / 2)
  if selected and not data.disabled then
    rect(lg, "gold5", x, y, 2, h)
    arrow(lg, x + 8, y + math.floor(h / 2), 1, "gold5")
  end
  word(lg, data.label, x + 21, base, color, big and 2 or 1)
  if data.value then
    local edge = x + w - 12
    if data.adjust and not data.disabled then
      edge = edge - 10
      arrow(lg, edge + 6, base + 3, 1, color)
      arrow(lg, edge - text.width(data.value, "big") - 5, base + 3, -1, color)
    end
    right(lg, data.value, edge, base, color)
  end
end

local function title(lg, model)
  background(lg)
  frame(lg, 48, 57, 284, 245, "gold3")
  frame(lg, 353, 57, 239, 245, "teal3")
  sprite(lg, "hq", "intact", 66, 75, 2)
  word(lg, "EAGLE", 66, 139, "gold5", 7)
  word(lg, "DEFENSE", 66, 196, "white", 6)
  rect(lg, "gold2", 66, 259, 244, 2)
  word(lg, "50 STAGES / SOLO + LOCAL CO-OP", 66, 273, "metal5")
  for i, data in ipairs(model.rows) do
    row(lg, data, i == model.focus, 371, 85 + (i - 1) * 44, 203, 32)
  end
  bindings_hint(lg, model, 48, 330)
end

local function score_rows(lg, board, x, top, w)
  word(lg, "RANK", x + 12, top, "metal5")
  word(lg, "REACHED", x + 80, top, "metal5")
  right(lg, "SCORE", x + w - 12, top, "metal5")
  if #board == 0 then
    word(lg, "No ranked runs yet", x + 12, top + 23, "white")
  end
  for i, entry in ipairs(board) do
    local y = top + 14 + (i - 1) * 14
    rect(lg, i % 2 == 0 and "asph1" or "ink", x, y - 2, w, 13)
    word(lg, ("%02d"):format(i), x + 12, y, i == 1 and "gold5" or "white")
    word(
      lg,
      ("STAGE %02d"):format(entry.stage) .. (entry.completed and " / CLEAR" or ""),
      x + 80,
      y,
      "white"
    )
    right(lg, ("%07d"):format(entry.score), x + w - 12, y, "white")
  end
end

local function result(lg, data, x, y, w)
  local message = data.completed and "All 50 stages cleared"
    or reasons[data.reason]
    or "Campaign ended"
  word(lg, message .. (" / Stage %02d"):format(data.stage), x, y, "metal5")
  local cards = data.players == 2 and 3 or 1
  local width = math.floor((w - (cards - 1) * 8) / cards)
  for i = 1, cards do
    local f = faction[i]
    local label = i == 3 and "TEAM TOTAL" or f.name
    local xp = x + (i - 1) * (width + 8)
    widgets.well(lg, xp, y + 19, width, 43)
    word(lg, label, xp + 10, y + 26, f and f.hi or "white")
    word(lg, ("%07d"):format(i == 3 and data.total or data.scores[i]), xp + 10, y + 39, "white", 2)
  end
  local rank = data.rank and ("LOCAL RANK %02d"):format(data.rank)
    or data.ranked and "RANKED RUN"
    or "UNRANKED RUN"
  word(lg, rank, x, y + 72, data.rank and "gold5" or "metal5")
end

local function seat_cards(lg, model)
  for i = 1, 2 do
    local coop = i == 2
    local x = 64 + (i - 1) * 260
    local f = faction[i]
    frame(lg, x, 111, 252, 127, i == model.focus and f.hi or f.dim)
    if i == model.focus then
      rect(lg, "asph3", x + 1, 115, 250, 122)
      rect(lg, f.hi, x, 111, 2, 127)
      arrow(lg, x + 9, 203, 1, f.hi)
    end
    sprite(lg, "lancer", "p1", x + 20, 128, 2)
    if coop then
      sprite(lg, "lancer", "p2", x + 76, 128, 2)
    end
    word(lg, model.rows[i].label, x + 20, 196, f.hi, 2)
    right(lg, model.rows[i].value, x + 233, 220, "metal5")
  end
end

function M.draw(lg, model)
  if model.id == "title" then
    title(lg, model)
    if model.status then
      word(lg, model.status, 48, 310, "gold5")
    end
    lg.setColor(1, 1, 1, 1)
    return
  end
  if model.modal then
    lg.setColor(0, 0, 0, 0.62)
    lg.rectangle("fill", 0, 0, 640, 360)
  else
    background(lg)
  end
  local x, y, w = 48, 34, 544
  frame(lg, x, y, w, 284, model.result and "teal3" or "gold3")
  word(lg, "EAGLE DEFENSE", x + 16, y + 14, "metal5")
  word(lg, model.title, x + 16, y + 30, "white", 3)
  local top, step, height = 98, 23, 19
  if model.id == "mode" then
    seat_cards(lg, model)
    top, step, height = 241, 1, 27
  elseif model.result then
    result(lg, model.result, x + 16, 95, w - 32)
    top, step, height = 187, 29, 24
  elseif model.pause and model.id == "pause" then
    local p = model.pause
    word(lg, ("STAGE %02d / %s"):format(p.stage, p.name), x + 16, 94, "metal5")
    right(lg, p.ranked and "RANKED RUN" or "UNRANKED RUN", x + w - 16, 94, "metal5")
    top, step, height = 114, 29, 24
  elseif model.board then
    score_rows(lg, model.board, x + 16, 127, w - 32)
  elseif model.id == "confirm" or model.id == "discard" or model.id == "capture" then
    top, step, height = 145, 39, 31
  end

  for i, data in ipairs(model.rows) do
    local row_y = top + (i - 1) * step
    if model.board and i == 2 then
      row_y = 282
    end
    if model.id ~= "mode" or i == 3 then
      row(lg, data, i == model.focus, x + 16, row_y, w - 32, height)
    end
  end
  local selected = model.rows[model.focus]
  -- Confirmation text stays visible while either action has focus.
  if model.id == "confirm" or model.id == "capture" then
    word(lg, selected.detail or "", x + 16, 121, "metal5")
  elseif not model.board and selected.detail and not model.status then
    word(lg, selected.detail, x + 16, 298, "metal5")
  end
  if model.status then
    word(lg, model.status, x + 16, 298, "gold5")
  end
  if model.modal then
    rect(lg, "void", x, 324, w, 18)
  end
  bindings_hint(lg, model, x + (model.modal and 8 or 0), 330)
  if selected.adjust and not selected.disabled then
    right(lg, "LEFT / RIGHT ADJUST", x + w - 8, 330, "metal5")
  end
  lg.setColor(1, 1, 1, 1)
end

function M.status(lg, message)
  local width = text.width(message, "big")
  local left = 320 - math.floor(width / 2)
  rect(lg, "void", left - 8, 335, width + 16, 20)
  word(lg, message, left, 341, "gold5")
  lg.setColor(1, 1, 1, 1)
end

local card
function M.stage_card(lg, transition, chapter, motion)
  local previous = lg.getCanvas()
  if not card then
    card = lg.newCanvas(640, 360, { dpiscale = 1 })
    card:setFilter("nearest", "nearest")
  end
  lg.setCanvas(card)
  background(lg)
  frame(lg, 148, 88, 344, 184, "gold3")
  word(lg, ("CHAPTER %02d / %s"):format(chapter, config.chapters[chapter].env), 172, 115, "gold5")
  word(lg, ("STAGE %02d"):format(transition.stage), 172, 145, "white", 5)
  word(lg, "PREPARING BATTLEFIELD", 172, 218, "metal5")
  rect(lg, "gold2", 172, 240, 296, 2)
  lg.setCanvas(previous)
  local alpha = 1
  if motion then
    alpha = transition.installed and 1 - math.min(1, transition.out / 0.12)
      or math.min(1, transition.time / 0.12)
  end
  lg.setColor(alpha, alpha, alpha, alpha)
  lg.setBlendMode("alpha", "premultiplied")
  lg.draw(card, 0, 0)
  lg.setBlendMode("alpha")
  lg.setColor(1, 1, 1, 1)
end

return M
