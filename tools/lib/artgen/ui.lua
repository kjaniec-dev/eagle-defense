-- HUD sprites (G3 R2): the original bitmap font faces (tools/lib/pixfont.lua,
-- migrated from the G1 spike) as white glyphs that the HUD tints with exact
-- palette colours, and the full-colour HUD icons and badges. Pure Lua,
-- deterministic. UI is exempt from the terrain hue rule (ART_DIRECTION §2.2
-- applies to terrain) and may use the faction hues: the P1 panel is gold,
-- the P2 panel teal.

local pixfont = require("tools.lib.pixfont")

local M = {}

local function grid(w, h)
  local px = {}
  for i = 1, w * h do
    px[i] = 0
  end
  return { w = w, h = h, px = px }
end

local function set(g, x, y, v)
  if x >= 0 and y >= 0 and x < g.w and y < g.h then
    g.px[y * g.w + x + 1] = v
  end
end

-- Glyphs of one face, white, variant "c<byte>" per character (sorted).
function M.glyphs(spec, c)
  local face = pixfont.faces[spec.face]
  local chars = {}
  for ch in pairs(face.glyphs) do
    chars[#chars + 1] = ch
  end
  table.sort(chars)
  local out = {}
  local white = c.P("white")
  for _, ch in ipairs(chars) do
    local rows = face.glyphs[ch]
    local g = grid(face.w, face.h)
    for y, row in ipairs(rows) do
      for x = 1, #row do
        if row:sub(x, x) == "#" then
          set(g, x - 1, y - 1, white)
        end
      end
    end
    out[#out + 1] = { variant = "c" .. ch:byte(), frame = 0, grid = g }
  end
  return out
end

-- Draws a character map onto a grid with a legend { char -> colour name }.
local function stamp(c, rows, legend)
  local g = grid(#rows[1], #rows)
  for y, row in ipairs(rows) do
    for x = 1, #row do
      local name = legend[row:sub(x, x)]
      if name then
        set(g, x - 1, y - 1, c.P(name))
      end
    end
  end
  return g
end

local function fix(rows, w)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = (r .. string.rep(".", w)):sub(1, w)
  end
  return out
end

-- Power stars (9 x 9): variants p1 (gold), p2 (teal), off (dark socket).
function M.star(spec, c)
  local rows = fix({
    "....o....",
    "...o5o...",
    "...o4o...",
    "ooo543ooo",
    "o5444333o",
    ".o44433o.",
    "..o4o3o..",
    ".o4o.o3o.",
    ".oo...oo.",
  }, 9)
  local out = {}
  local legends = {
    p1 = { o = "gold1", ["5"] = "gold5", ["4"] = "gold4", ["3"] = "gold3" },
    p2 = { o = "teal1", ["5"] = "teal5", ["4"] = "teal4", ["3"] = "teal3" },
    off = { o = "asph4", ["5"] = "asph3", ["4"] = "asph2", ["3"] = "asph2" },
  }
  for _, v in ipairs({ "p1", "p2", "off" }) do
    out[#out + 1] = { variant = v, frame = 0, grid = stamp(c, rows, legends[v]) }
  end
  return out
end

-- Shell icons (9 x 9, a round on its side): variants match the projectile
-- types (player, fast, power) and their colours.
function M.shell(spec, c)
  local rows = {
    ".........",
    ".........",
    ".ooooo...",
    "obbbbtto.",
    "oBBBBTTTo",
    "obbbbtto.",
    ".ooooo...",
    ".........",
    ".........",
  }
  local out = {}
  local tips =
    { player = { "steel5", "white" }, fast = { "gold4", "gold5" }, power = { "orange", "gold5" } }
  for _, v in ipairs({ "player", "fast", "power" }) do
    local legend = { o = "void", b = "metal4", B = "metal5", t = tips[v][1], T = tips[v][2] }
    out[#out + 1] = { variant = v, frame = 0, grid = stamp(c, rows, legend) }
  end
  return out
end

-- Small icons (9 x 9): target (dummy hits), dent (hits taken), brick
-- (cells destroyed), clash (bullet cancels), and the preview-only life,
-- enemy and flag icons.
function M.icon(spec, c)
  local defs = {
    target = {
      rows = {
        "..ooooo..",
        ".o55555o.",
        "o5rrrrr3o",
        "o5r555r3o",
        "o5r5r5r3o",
        "o5r555r3o",
        "o5rrrrr3o",
        ".o33333o.",
        "..ooooo..",
      },
      legend = { o = "void", ["5"] = "steel5", ["3"] = "steel3", r = "crimson" },
    },
    dent = {
      rows = {
        ".ooooooo.",
        "o5544433o",
        "o54o4433o",
        "o544o433o",
        "o5443o33o",
        "o544o333o",
        "o54o4333o",
        "o3333333o",
        ".ooooooo.",
      },
      legend = { o = "void", ["5"] = "metal5", ["4"] = "metal4", ["3"] = "metal3" },
    },
    brick = {
      rows = {
        ".........",
        "ooooooooo",
        "o554o554o",
        "o433o433o",
        "ooooooooo",
        "o4o5544oo",
        "o3o4333oo",
        "ooooooooo",
        ".........",
      },
      legend = { o = "brick1", ["5"] = "brick5", ["4"] = "brick4", ["3"] = "brick3" },
    },
    clash = {
      rows = {
        "w...y...w",
        ".w..y..w.",
        "..w.o.w..",
        "...ooo...",
        "yyoowooyy",
        "...ooo...",
        "..w.o.w..",
        ".w..y..w.",
        "w...y...w",
      },
      legend = { w = "white", y = "gold5", o = "orange" },
    },
    life_p1 = {
      rows = {
        "....o....",
        "...o5o...",
        ".oo454oo.",
        "o4o545o4o",
        "o4o444o4o",
        "o4o434o4o",
        "o4o333o4o",
        "o3ooooo3o",
        ".o.....o.",
      },
      legend = { o = "void", ["5"] = "gold5", ["4"] = "gold4", ["3"] = "gold2" },
    },
    life_p2 = {
      rows = {
        "....o....",
        "...o5o...",
        ".oo454oo.",
        "o4o545o4o",
        "o4o444o4o",
        "o4o434o4o",
        "o4o333o4o",
        "o3ooooo3o",
        ".o.....o.",
      },
      legend = { o = "void", ["5"] = "teal5", ["4"] = "teal4", ["3"] = "teal2" },
    },
    enemy = {
      rows = {
        ".........",
        "....o....",
        "..oo4oo..",
        ".o4o5o4o.",
        ".o4o44o4.",
        ".o4o43o4o",
        ".o3ooooo3",
        "..o.....o",
        ".........",
      },
      legend = { o = "void", ["5"] = "steel5", ["4"] = "steel4", ["3"] = "steel2" },
    },
    flag = {
      rows = {
        "o........",
        "orrrr....",
        "orrRrrr..",
        "orrrrrr..",
        "orr......",
        "o........",
        "o........",
        "o........",
        "oo.......",
      },
      legend = { o = "metal5", r = "red", R = "white" },
    },
  }
  local order = { "target", "dent", "brick", "clash", "life_p1", "life_p2", "enemy", "flag" }
  local out = {}
  for _, name in ipairs(order) do
    local d = defs[name]
    out[#out + 1] = { variant = name, frame = 0, grid = stamp(c, fix(d.rows, 9), d.legend) }
  end
  return out
end

-- Slanted player badge (30 x 13) with "1P" / "2P" in the big face: a lit
-- top edge, the faction plate, a dark bottom edge.
function M.badge(spec, c)
  local out = {}
  local ramps = {
    p1 = { "gold5", "gold4", "gold3", "gold2", "gold1" },
    p2 = { "teal5", "teal4", "teal3", "teal2", "teal1" },
  }
  for _, v in ipairs({ "p1", "p2" }) do
    local r = ramps[v]
    local g = grid(30, 13)
    for y = 0, 12 do
      local slant = math.floor((12 - y) / 2)
      for x = slant, 29 - (6 - slant) do
        local col
        if y == 0 then
          col = r[1]
        elseif y == 12 then
          col = r[5]
        elseif x == slant then
          col = r[2]
        else
          col = y < 6 and r[3] or r[4]
        end
        set(g, x, y, c.P(col))
      end
    end
    local text = v == "p1" and "1P" or "2P"
    local face = pixfont.faces.big
    for i = 1, #text do
      local rows = face.glyphs[text:sub(i, i)]
      for y, row in ipairs(rows) do
        for x = 1, #row do
          if row:sub(x, x) == "#" then
            local gx, gy = 8 + (i - 1) * 7 + x - 1, 3 + y - 1
            set(g, gx + 1, gy + 1, c.P(r[5]))
            set(g, gx, gy, c.P("void"))
          end
        end
      end
    end
    out[#out + 1] = { variant = v, frame = 0, grid = g }
  end
  return out
end

return M
