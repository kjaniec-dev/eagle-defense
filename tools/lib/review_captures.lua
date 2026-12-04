-- In-game review captures: pure verification logic (no `love`).
--
-- tools/review_captures.sh runs the real app (make smoke machinery) at a
-- 1920x1080 window for both arenas and stores, per arena, two separately
-- named files:
--   ingame-<arena>-canvas-640x360-sandbox.png    the internal game canvas
--   ingame-<arena>-window-1920x1080-sandbox.png  the presented window
-- tools/review_verify (a CPU-only LÖVE tool that only decodes the PNGs)
-- uses this module to check, and fail closed, that
--   * each file name matches its PNG IHDR and decoded dimensions;
--   * the smoke log line is SMOKE OK for the expected arena, with
--     logical=1920x1080, screenshot=1920x1080, canvas=640x360, integer
--     mode, no problems, out= the canvas file, on Linux with llvmpipe (the
--     label below claims that, so it must be true);
--   * the window capture is an exact nearest-neighbour integer upscale of
--     the canvas at the scale and offset the app reported: every canvas
--     pixel equals every pixel of its scale x scale block (8-bit RGB, no
--     tolerance) and every pixel outside the scaled canvas is black.
-- The app runs its own check (src/app/upscale_check.lua) on the in-memory
-- images; this one is independent: it decodes the files that are kept.

local M = {}

M.ARENAS = { "g1_arena", "g2_terrain" }
M.CANVAS_W, M.CANVAS_H = 640, 360
M.WINDOW_W, M.WINDOW_H = 1920, 1080
M.LABEL = "SANDBOX evidence (Linux, Xvfb, software GL llvmpipe); not native"

local KINDS = { canvas = true, window = true }

function M.file_name(arena, kind, w, h)
  assert(KINDS[kind], "kind must be canvas or window")
  return ("ingame-%s-%s-%dx%d-sandbox.png"):format(arena, kind, w, h)
end

-- Parses a capture file name (a path is allowed; only the basename counts).
-- Returns { arena, kind, w, h } or nil, reason.
function M.parse_name(path)
  local base = path:match("([^/\\]+)$") or path
  local arena, kind, w, h = base:match("^ingame%-([%w_]+)%-(%a+)%-(%d+)x(%d+)%-sandbox%.png$")
  if not arena then
    return nil, "not an ingame-<arena>-<canvas|window>-<W>x<H>-sandbox.png name: " .. base
  end
  if not KINDS[kind] then
    return nil, "unknown capture kind '" .. kind .. "' in " .. base
  end
  return { arena = arena, kind = kind, w = tonumber(w), h = tonumber(h) }
end

local PNG_SIG = "\137PNG\r\n\26\n"

local function be32(s, at)
  local a, b, c, d = s:byte(at, at + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

-- Width and height from a PNG's IHDR chunk, or nil, reason. Same rules as
-- png_dims in tools/lib/portable.sh.
function M.png_dims(bytes)
  if #bytes < 24 or bytes:sub(1, 8) ~= PNG_SIG then
    return nil, "not a PNG (bad signature or truncated)"
  end
  if be32(bytes, 9) ~= 13 or bytes:sub(13, 16) ~= "IHDR" then
    return nil, "first chunk is not a 13-byte IHDR"
  end
  local w, h = be32(bytes, 17), be32(bytes, 21)
  if w < 1 or h < 1 or w > 0x7fffffff or h > 0x7fffffff then
    return nil, "invalid IHDR dimensions"
  end
  return w, h
end

-- Parses a smoke report line (src/app/app.lua smoke_report):
--   SMOKE OK ticks=.. state=.. p1=.. p2=.. hash=.. arena=.. logical=WxH ...
--   renderer=<name / version / vendor / device> os=<os>
-- The renderer and os values can contain spaces; the others do not. Returns
-- { status = "OK"|"FAIL", fields = { key = value } } or nil, reason.
function M.parse_smoke_line(line)
  local status, rest = line:match("^SMOKE (%u+) (.*)$")
  if not status then
    return nil, "not a SMOKE report line"
  end
  local fields = {}
  -- love.system.getOS() can contain a space ("OS X"), so os= runs to the end.
  local before, renderer, os_name = rest:match("^(.-) renderer=(.-) os=(.-)%s*$")
  if not before then
    return nil, "SMOKE line has no renderer= ... os= tail"
  end
  for key, value in before:gmatch("([%w_]+)=(%S*)") do
    if fields[key] ~= nil then
      return nil, "duplicate field " .. key
    end
    fields[key] = value
  end
  fields.renderer, fields.os = renderer, os_name
  return { status = status, fields = fields }
end

-- Finds the one SMOKE OK/FAIL report line in a log text.
function M.find_smoke_line(log)
  local found
  for line in (log .. "\n"):gmatch("([^\n]*)\n") do
    line = line:gsub("\r$", "")
    if line:match("^SMOKE OK ") or line:match("^SMOKE FAIL") then
      if found then
        return nil, "more than one SMOKE report line"
      end
      found = line
    end
  end
  if not found then
    return nil, "no SMOKE report line"
  end
  return found
end

-- Checks a parsed smoke line against the capture expectations:
--   expect = { arena, logical = "WxH", screenshot = "WxH", canvas = "WxH",
--              out = canvas path the app wrote }
-- Returns a list of problems (empty = ok).
function M.smoke_problems(parsed, expect)
  local p = {}
  local f = parsed.fields
  local function want(key, value)
    if f[key] ~= value then
      p[#p + 1] = ("%s=%s (expected %s)"):format(key, tostring(f[key]), value)
    end
  end
  if parsed.status ~= "OK" then
    p[#p + 1] = "status " .. tostring(parsed.status) .. " (expected SMOKE OK)"
  end
  want("arena", expect.arena)
  want("logical", expect.logical)
  want("screenshot", expect.screenshot)
  want("canvas", expect.canvas)
  want("mode", "integer")
  want("problems", "none")
  want("mismatches", "0")
  want("letterbox_bad", "0")
  if expect.out then
    want("out", expect.out)
  end
  want("os", "Linux")
  if not (f.renderer or ""):lower():find("llvmpipe", 1, true) then
    p[#p + 1] = "renderer is not llvmpipe (the SANDBOX label would be wrong): "
      .. tostring(f.renderer)
  end
  if not (f.scale or ""):match("^%d+$") then
    p[#p + 1] = "scale=" .. tostring(f.scale) .. " is not an integer"
  end
  if not (f.offset or ""):match("^%d+,%d+$") then
    p[#p + 1] = "offset=" .. tostring(f.offset) .. " is not x,y"
  end
  return p
end

-- Scale and offset reported by the app (fields of a parsed smoke line).
function M.scale_offset(fields)
  local ox, oy = (fields.offset or ""):match("^(%d+),(%d+)$")
  return tonumber(fields.scale), tonumber(ox), tonumber(oy)
end

-- Exact nearest-neighbour upscale check.
--   canvas, window = { w, h, get = function(x, y) -> r, g, b (0..255) }
-- Every window pixel is visited once: inside the scaled canvas it must equal
-- the canvas pixel it maps to, outside it must be black (letterbox).
-- Returns res = { checked, mismatches, letterbox_checked, letterbox_bad,
-- first = { x, y } | nil } and a list of problems (empty = pass).
function M.verify_upscale(canvas, window, scale, ox, oy)
  local res = { checked = 0, mismatches = 0, letterbox_checked = 0, letterbox_bad = 0 }
  local p = {}
  if type(scale) ~= "number" or scale < 1 or scale ~= math.floor(scale) then
    p[#p + 1] = "scale " .. tostring(scale) .. " is not a positive integer"
    return res, p
  end
  if ox < 0 or oy < 0 or ox + canvas.w * scale > window.w or oy + canvas.h * scale > window.h then
    p[#p + 1] = ("canvas %dx%d at x%d, offset %d,%d does not fit the window %dx%d"):format(
      canvas.w,
      canvas.h,
      scale,
      ox,
      oy,
      window.w,
      window.h
    )
    return res, p
  end
  local cw, ch = canvas.w, canvas.h
  for wy = 0, window.h - 1 do
    local cy = math.floor((wy - oy) / scale)
    for wx = 0, window.w - 1 do
      local cx = math.floor((wx - ox) / scale)
      local r, g, b = window.get(wx, wy)
      if cx >= 0 and cy >= 0 and cx < cw and cy < ch then
        res.checked = res.checked + 1
        local cr, cg, cb = canvas.get(cx, cy)
        if r ~= cr or g ~= cg or b ~= cb then
          res.mismatches = res.mismatches + 1
          res.first = res.first or { wx, wy }
        end
      else
        res.letterbox_checked = res.letterbox_checked + 1
        if r ~= 0 or g ~= 0 or b ~= 0 then
          res.letterbox_bad = res.letterbox_bad + 1
          res.first = res.first or { wx, wy }
        end
      end
    end
  end
  local content = cw * ch * scale * scale
  if res.checked ~= content then
    p[#p + 1] = ("pixels_checked %d ~= %d"):format(res.checked, content)
  end
  if res.letterbox_checked ~= window.w * window.h - content then
    p[#p + 1] = ("letterbox_checked %d ~= %d"):format(
      res.letterbox_checked,
      window.w * window.h - content
    )
  end
  if res.mismatches > 0 then
    p[#p + 1] = ("%d window pixel(s) differ from the canvas, first at %d,%d"):format(
      res.mismatches,
      res.first[1],
      res.first[2]
    )
  end
  if res.letterbox_bad > 0 then
    p[#p + 1] = ("%d letterbox pixel(s) are not black"):format(res.letterbox_bad)
  end
  return res, p
end

-- Checks a file's name against its IHDR and decoded dimensions and the
-- expected arena, kind and size. Returns a list of problems.
function M.file_problems(path, bytes, decoded_w, decoded_h, expect)
  local p = {}
  local name, why = M.parse_name(path)
  if not name then
    return { why }
  end
  if name.arena ~= expect.arena or name.kind ~= expect.kind then
    p[#p + 1] = ("%s: names %s/%s, expected %s/%s"):format(
      path,
      name.arena,
      name.kind,
      expect.arena,
      expect.kind
    )
  end
  if name.w ~= expect.w or name.h ~= expect.h then
    p[#p + 1] = ("%s: name says %dx%d, expected %dx%d"):format(
      path,
      name.w,
      name.h,
      expect.w,
      expect.h
    )
  end
  local w, h = M.png_dims(bytes)
  if not w then
    p[#p + 1] = path .. ": " .. h
  elseif w ~= name.w or h ~= name.h then
    p[#p + 1] = ("%s: PNG IHDR is %dx%d but the name says %dx%d"):format(path, w, h, name.w, name.h)
  end
  if decoded_w ~= name.w or decoded_h ~= name.h then
    p[#p + 1] = ("%s: decoded image is %sx%s but the name says %dx%d"):format(
      path,
      tostring(decoded_w),
      tostring(decoded_h),
      name.w,
      name.h
    )
  end
  return p
end

return M
