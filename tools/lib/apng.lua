-- Animated PNG (APNG) assembler for the G3 animation previews (G3_PLAN
-- §12.3). Pure Lua + the LuaJIT `bit` library: it takes complete PNG files
-- (as encoded by LÖVE) of equal size, keeps the first file's IHDR, and
-- rewrites each frame's IDAT chunks as the default image (frame 1) or as
-- fdAT chunks, adding acTL and fcTL chunks. No new dependency.
-- APNG is shown animated by browsers and macOS Quick Look; other viewers
-- show frame 1.

local bit = require("bit")

local M = {}

local SIG = "\137PNG\r\n\26\n"

local CRC_TABLE = {}
for n = 0, 255 do
  local c = n
  for _ = 1, 8 do
    if bit.band(c, 1) == 1 then
      c = bit.bxor(0xEDB88320, bit.rshift(c, 1))
    else
      c = bit.rshift(c, 1)
    end
  end
  CRC_TABLE[n] = c
end

-- CRC-32 (ISO 3309 / PNG), returned as an unsigned number.
function M.crc32(s)
  local c = 0xFFFFFFFF
  for i = 1, #s do
    c = bit.bxor(CRC_TABLE[bit.band(bit.bxor(c, s:byte(i)), 0xFF)], bit.rshift(c, 8))
  end
  c = bit.bxor(c, 0xFFFFFFFF)
  if c < 0 then
    c = c + 4294967296
  end
  return c
end

local function u32(n)
  return string.char(
    math.floor(n / 16777216) % 256,
    math.floor(n / 65536) % 256,
    math.floor(n / 256) % 256,
    n % 256
  )
end

local function u16(n)
  return string.char(math.floor(n / 256) % 256, n % 256)
end

local function read_u32(s, i)
  local a, b, c, d = s:byte(i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

local function chunk(kind, data)
  return u32(#data) .. kind .. data .. u32(M.crc32(kind .. data))
end
M.chunk = chunk

-- Splits a PNG file into { { kind, data }, ... }. Raises on a bad file.
function M.chunks(png)
  assert(png:sub(1, 8) == SIG, "apng: not a PNG file")
  local out, i = {}, 9
  while i <= #png do
    local len = read_u32(png, i)
    local kind = png:sub(i + 4, i + 7)
    out[#out + 1] = { kind, png:sub(i + 8, i + 7 + len) }
    i = i + 12 + len
  end
  return out
end

-- frames: list of PNG byte strings (same size). delay = num/den seconds.
-- Returns the APNG bytes (looping forever).
function M.assemble(frames, delay_num, delay_den)
  assert(#frames >= 1, "apng: no frames")
  local first = M.chunks(frames[1])
  local ihdr = first[1]
  assert(ihdr[1] == "IHDR", "apng: IHDR must come first")
  local w, h = read_u32(ihdr[2], 1), read_u32(ihdr[2], 5)
  local parts = { SIG, chunk("IHDR", ihdr[2]), chunk("acTL", u32(#frames) .. u32(0)) }
  local seq = 0
  local function fctl()
    local d = u32(seq)
      .. u32(w)
      .. u32(h)
      .. u32(0)
      .. u32(0)
      .. u16(delay_num)
      .. u16(delay_den)
      .. "\0\0"
    seq = seq + 1
    return chunk("fcTL", d)
  end
  -- a paletted encoder may pick a different palette per frame; frames must
  -- share the first frame's colour type, PLTE and tRNS, or colours break
  local function header(cs)
    local hdr = { ihdr = cs[1][2]:sub(9, 13) }
    for _, c in ipairs(cs) do
      if c[1] == "PLTE" or c[1] == "tRNS" then
        hdr[c[1]] = c[2]
      end
    end
    return hdr
  end
  local h1 = header(first)
  for fi, png in ipairs(frames) do
    local cs = M.chunks(png)
    local fw, fh = read_u32(cs[1][2], 1), read_u32(cs[1][2], 5)
    assert(fw == w and fh == h, "apng: frame sizes differ")
    local hf = header(cs)
    assert(
      hf.ihdr == h1.ihdr and hf.PLTE == h1.PLTE and hf.tRNS == h1.tRNS,
      ("apng: frame %d has a different colour type or palette"):format(fi)
    )
    parts[#parts + 1] = fctl()
    for _, c in ipairs(cs) do
      if c[1] == "IDAT" then
        if fi == 1 then
          parts[#parts + 1] = chunk("IDAT", c[2])
        else
          parts[#parts + 1] = chunk("fdAT", u32(seq) .. c[2])
          seq = seq + 1
        end
      elseif fi == 1 and c[1] ~= "IHDR" and c[1] ~= "IEND" then
        -- ancillary chunks of the first frame (e.g. sRGB) precede IDAT
        table.insert(parts, #parts, chunk(c[1], c[2]))
      end
    end
  end
  parts[#parts + 1] = chunk("IEND", "")
  return table.concat(parts)
end

return M
