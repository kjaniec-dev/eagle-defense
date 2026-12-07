-- The palette-ramp light LUT (G3_PLAN §10.3, clarification C2; R3).
-- Pure Lua (no `love`). From the master palette and the lighting chains of
-- art/src/light_ramps.lua it builds a 48 x 8 palette-indexed grid:
-- column i - 1 is palette index i; row 3 is neutral (the colour itself);
-- row 3 + s is the colour s steps along its home chain (rows 0-2 darker,
-- 4-7 brighter), continued into the chain's below/above lists and then
-- clamped. tools/build_sprites writes it to assets/sprites/light_lut.png
-- and `make art-check` compares the decoded RGBA with the committed file.

local serialize = require("src.core.serialize")

local M = {}

M.PATH = "art/src/light_ramps.lua"
M.OUT = "assets/sprites/light_lut.png"
M.LEVELS = 8
M.NEUTRAL = 3

-- Decodes and validates the chains against the palette `pal` (from
-- spritec.parse_gpl). Returns home (name -> { chain, pos }) or errors.
function M.homes(chains, pal)
  local known = {}
  for _, c in ipairs(pal.colors) do
    known[c.name] = true
  end
  local home = {}
  for _, ch in ipairs(chains) do
    for _, list in ipairs({ ch.below, ch.colors, ch.above }) do
      for _, name in ipairs(list) do
        assert(known[name], "lightlut: unknown colour " .. tostring(name) .. " in " .. ch.name)
      end
    end
    for pos, name in ipairs(ch.colors) do
      assert(not home[name], "lightlut: colour " .. name .. " has two home chains")
      home[name] = { chain = ch, pos = pos }
    end
  end
  for _, c in ipairs(pal.colors) do
    assert(home[c.name], "lightlut: colour " .. c.name .. " has no home chain")
  end
  return home
end

-- The colour name s steps from `name` (negative s = darker).
function M.step(home, name, s)
  local h = home[name]
  if s > 0 and h.chain.no_brighten then
    return name -- a no_brighten chain (the outline colours) only darkens
  end
  local ch, p = h.chain, h.pos + s
  local n = #ch.colors
  if p >= 1 and p <= n then
    return ch.colors[p]
  elseif p < 1 then
    local below = ch.below
    if #below == 0 then
      return ch.colors[1]
    end
    return below[math.min(1 - p, #below)]
  end
  local above = ch.above
  if #above == 0 then
    return ch.colors[n]
  end
  return above[math.min(p - n, #above)]
end

-- Builds the LUT grid { w = 48, h = 8, px = { palette indices } } from the
-- chain file text and the palette.
function M.build(text, pal)
  local data = assert(serialize.decode(assert(text, "lightlut: missing " .. M.PATH)))
  local home = M.homes(data.chains, pal)
  local index = {}
  for i, c in ipairs(pal.colors) do
    index[c.name] = i
  end
  local w = #pal.colors
  local grid = { w = w, h = M.LEVELS, px = {} }
  for row = 0, M.LEVELS - 1 do
    for i, c in ipairs(pal.colors) do
      grid.px[row * w + i] = index[M.step(home, c.name, row - M.NEUTRAL)]
    end
  end
  return grid
end

return M
