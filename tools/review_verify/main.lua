-- Review-capture verifier, run by tools/review_captures.sh from the repo
-- root:
--
--   love tools/review_verify --arena <name> --canvas <png> --window <png>
--        --log <smoke log> --smoke-out <canvas path the app wrote>
--
-- Decodes both PNG files (love.image only) and applies the pure checks in
-- tools/lib/review_captures.lua: names vs IHDR vs decoded dimensions, the
-- smoke log line, and the exact integer nearest-neighbour upscale at the
-- scale and offset the app reported. Prints one `REVIEW OK ...` line, or
-- `REVIEW FAIL` plus the problems on stderr. Exit status 0 = OK, 1 = fail.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua;" .. package.path

local rc = require("tools.lib.review_captures")

local function read(path)
  local f, err = io.open(path, "rb")
  if not f then
    error("cannot read " .. path .. ": " .. tostring(err))
  end
  local s = f:read("*a")
  f:close()
  return s
end

local function parse_args(list)
  local opts = {}
  local k = 1
  while k <= #list do
    local key = list[k]:match("^%-%-([%w%-]+)$")
    assert(key and list[k + 1], "usage: --arena A --canvas P --window P --log P --smoke-out P")
    opts[key] = list[k + 1]
    k = k + 2
  end
  for _, key in ipairs({ "arena", "canvas", "window", "log", "smoke-out" }) do
    assert(opts[key], "missing --" .. key)
  end
  return opts
end

-- ImageData -> { w, h, get(x, y) -> r, g, b as 0..255 integers }.
local function grid(img)
  local w, h = img:getDimensions()
  return {
    w = w,
    h = h,
    get = function(x, y)
      local r, g, b = img:getPixel(x, y)
      return math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)
    end,
  }
end

local function decode(path, bytes)
  local name = path:match("([^/]+)$")
  return love.image.newImageData(love.filesystem.newFileData(bytes, name))
end

local function verify(opts)
  local problems = {}
  local function add(list)
    for _, p in ipairs(list) do
      problems[#problems + 1] = p
    end
  end

  local canvas_bytes, window_bytes = read(opts.canvas), read(opts.window)
  local canvas_img, window_img =
    decode(opts.canvas, canvas_bytes), decode(opts.window, window_bytes)
  local canvas, window = grid(canvas_img), grid(window_img)
  add(rc.file_problems(opts.canvas, canvas_bytes, canvas.w, canvas.h, {
    arena = opts.arena,
    kind = "canvas",
    w = rc.CANVAS_W,
    h = rc.CANVAS_H,
  }))
  add(rc.file_problems(opts.window, window_bytes, window.w, window.h, {
    arena = opts.arena,
    kind = "window",
    w = rc.WINDOW_W,
    h = rc.WINDOW_H,
  }))

  local line, why = rc.find_smoke_line(read(opts.log))
  local parsed
  if line then
    parsed, why = rc.parse_smoke_line(line)
  end
  if not parsed then
    add({ opts.log .. ": " .. why })
    return problems
  end
  add(rc.smoke_problems(parsed, {
    arena = opts.arena,
    logical = ("%dx%d"):format(rc.WINDOW_W, rc.WINDOW_H),
    screenshot = ("%dx%d"):format(rc.WINDOW_W, rc.WINDOW_H),
    canvas = ("%dx%d"):format(rc.CANVAS_W, rc.CANVAS_H),
    out = opts["smoke-out"],
  }))
  if #problems > 0 then
    return problems
  end

  local scale, ox, oy = rc.scale_offset(parsed.fields)
  local res, upscale = rc.verify_upscale(canvas, window, scale, ox, oy)
  add(upscale)
  return problems,
    ("arena=%s canvas=%dx%d window=%dx%d scale=%d offset=%d,%d pixels_checked=%d"):format(
      opts.arena,
      canvas.w,
      canvas.h,
      window.w,
      window.h,
      scale,
      ox,
      oy,
      res.checked
    ) .. (" mismatches=%d letterbox_checked=%d letterbox_bad=%d"):format(
      res.mismatches,
      res.letterbox_checked,
      res.letterbox_bad
    )
end

function love.run()
  local status = 1
  local ok, err = pcall(function()
    local problems, summary = verify(parse_args(love.arg.parseGameArguments(arg)))
    if #problems == 0 then
      print("REVIEW OK " .. summary)
      status = 0
    else
      print("REVIEW FAIL " .. (summary or ""))
      for _, p in ipairs(problems) do
        io.stderr:write("review_verify: ", p, "\n")
      end
    end
  end)
  if not ok then
    print("REVIEW FAIL")
    io.stderr:write("review_verify: ", tostring(err), "\n")
    status = 1
  end
  return function()
    return status
  end
end
