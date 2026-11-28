local rc = require("tools.lib.review_captures")
local fs = require("tools.lib.fs")

-- A minimal PNG prefix: signature + IHDR(length 13) with w, h. Enough for
-- the IHDR parser (the decoder is LÖVE's, exercised by review_captures.sh).
local function be32(v)
  return string.char(
    math.floor(v / 16777216) % 256,
    math.floor(v / 65536) % 256,
    math.floor(v / 256) % 256,
    v % 256
  )
end
local function png_head(w, h)
  return "\137PNG\r\n\26\n" .. be32(13) .. "IHDR" .. be32(w) .. be32(h) .. "\8\6\0\0\0"
end

-- A real report line from tools/review_captures.sh (Linux sandbox).
local LINE = "SMOKE OK ticks=120 state=arena p1=1408,2688 p2=1664,2652 hash=581f15d4"
  .. " arena=g1_arena logical=1920x1080 physical=1920x1080 dpi=1.00 screenshot=1920x1080"
  .. " mode=integer canvas=640x360 canvas_dpi=1.00 scale=3 offset=0,0"
  .. " pixels_checked=2073600 expected_checked=2073600 mismatches=0 letterbox_checked=0"
  .. " expected_letterbox=0 letterbox_bad=0 problems=none out=/b/smoke/smoke.png"
  .. " renderer=OpenGL / 4.5 (Core Profile) Mesa 26.0.8 / Mesa / llvmpipe (LLVM 21.1.8, 128 bits)"
  .. " os=Linux"

local EXPECT = {
  arena = "g1_arena",
  logical = "1920x1080",
  screenshot = "1920x1080",
  canvas = "640x360",
  out = "/b/smoke/smoke.png",
}

-- Grid from rows of RGB triples: { { {r,g,b}, ... }, ... }.
local function grid(rows)
  return {
    w = #rows[1],
    h = #rows,
    get = function(x, y)
      local c = rows[y + 1][x + 1]
      return c[1], c[2], c[3]
    end,
  }
end

-- Nearest-neighbour upscale of `src` by `k` into a w x h window at ox, oy
-- with a black letterbox.
local function upscale(src, k, w, h, ox, oy)
  local rows = {}
  for y = 0, h - 1 do
    local row = {}
    for x = 0, w - 1 do
      local cx, cy = math.floor((x - ox) / k), math.floor((y - oy) / k)
      if x >= ox and y >= oy and cx < src.w and cy < src.h then
        row[x + 1] = { src.get(cx, cy) }
      else
        row[x + 1] = { 0, 0, 0 }
      end
    end
    rows[y + 1] = row
  end
  return rows
end

local CANVAS = grid({
  { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 } },
  { { 10, 20, 30 }, { 40, 50, 60 }, { 255, 255, 255 } },
})

describe("review captures (pure verifier)", function()
  describe("names", function()
    it("round-trips canvas and window names", function()
      local n = rc.file_name("g1_arena", "canvas", 640, 360)
      assert.are.equal("ingame-g1_arena-canvas-640x360-sandbox.png", n)
      assert.are.same(
        { arena = "g1_arena", kind = "canvas", w = 640, h = 360 },
        rc.parse_name("docs/art/" .. n)
      )
      assert.are.same(
        { arena = "g2_terrain", kind = "window", w = 1920, h = 1080 },
        rc.parse_name(rc.file_name("g2_terrain", "window", 1920, 1080))
      )
    end)

    it("rejects the old R1 name that did not say what the file was", function()
      local n, why = rc.parse_name("ingame-g1_arena-1920x1080-sandbox.png")
      assert.is_nil(n)
      assert.is_truthy(why:find("not an ingame", 1, true))
      assert.is_nil(rc.parse_name("ingame-g1_arena-thumb-10x10-sandbox.png"))
      assert.is_nil(rc.parse_name("ingame-g1_arena-canvas-640x360-native.png"))
    end)
  end)

  describe("PNG IHDR dimensions", function()
    it("reads width and height", function()
      assert.are.same({ 640, 360 }, { rc.png_dims(png_head(640, 360)) })
      assert.are.same({ 1920, 1080 }, { rc.png_dims(png_head(1920, 1080) .. "rest") })
    end)

    it("rejects non-PNG, truncated and zero-size data", function()
      assert.is_nil(rc.png_dims("GIF89a" .. string.rep("\0", 30)))
      assert.is_nil(rc.png_dims(png_head(640, 360):sub(1, 20)))
      assert.is_nil(rc.png_dims(png_head(0, 360)))
    end)

    it("file_problems catches a 640x360 file named 1920x1080 (the R1 mistake)", function()
      local path = "x/ingame-g1_arena-window-1920x1080-sandbox.png"
      local want = { arena = "g1_arena", kind = "window", w = 1920, h = 1080 }
      local p = rc.file_problems(path, png_head(640, 360), 640, 360, want)
      assert.are.equal(2, #p)
      assert.is_truthy(p[1]:find("PNG IHDR is 640x360 but the name says 1920x1080", 1, true))
      assert.is_truthy(p[2]:find("decoded image is 640x360", 1, true))
      assert.are.same({}, rc.file_problems(path, png_head(1920, 1080), 1920, 1080, want))
      -- right size, wrong kind
      p = rc.file_problems(path, png_head(1920, 1080), 1920, 1080, {
        arena = "g1_arena",
        kind = "canvas",
        w = 1920,
        h = 1080,
      })
      assert.are.equal(1, #p)
    end)
  end)

  describe("smoke log line", function()
    it("parses every field, including the renderer with spaces", function()
      local parsed = assert(rc.parse_smoke_line(LINE))
      assert.are.equal("OK", parsed.status)
      local f = parsed.fields
      assert.are.equal("g1_arena", f.arena)
      assert.are.equal("1920x1080", f.logical)
      assert.are.equal("1920x1080", f.screenshot)
      assert.are.equal("640x360", f.canvas)
      assert.are.equal("3", f.scale)
      assert.are.equal("0,0", f.offset)
      assert.are.equal("/b/smoke/smoke.png", f.out)
      assert.are.equal("Linux", f.os)
      assert.are.equal(
        "OpenGL / 4.5 (Core Profile) Mesa 26.0.8 / Mesa / llvmpipe (LLVM 21.1.8, 128 bits)",
        f.renderer
      )
      assert.are.same({ 3, 0, 0 }, { rc.scale_offset(f) })
      assert.are.same({}, rc.smoke_problems(parsed, EXPECT))
    end)

    it("finds exactly one report line in a log", function()
      local log = "ALSA lib noise\nSMOKE start ticks=120\n" .. LINE .. "\n"
      assert.are.equal(LINE, rc.find_smoke_line(log))
      assert.is_nil(rc.find_smoke_line("SMOKE start ticks=120\n"))
      assert.is_nil(rc.find_smoke_line(log .. LINE .. "\n"))
    end)

    it("rejects lines that are not reports", function()
      assert.is_nil(rc.parse_smoke_line("SMOKE start ticks=120"))
      assert.is_nil(rc.parse_smoke_line("smoke: OK"))
    end)

    local function problems_for(from, to)
      local line = LINE:gsub(from, to, 1)
      assert.are_not.equal(LINE, line)
      return rc.smoke_problems(assert(rc.parse_smoke_line(line)), EXPECT)
    end

    it("fails closed on every expectation", function()
      assert.are.equal(1, #problems_for("^SMOKE OK", "SMOKE FAIL"))
      assert.are.equal(1, #problems_for("arena=g1_arena", "arena=g2_terrain"))
      assert.are.equal(1, #problems_for("logical=1920x1080", "logical=1280x720"))
      assert.are.equal(1, #problems_for("screenshot=1920x1080", "screenshot=3840x2160"))
      assert.are.equal(1, #problems_for("canvas=640x360", "canvas=1280x720"))
      assert.are.equal(1, #problems_for("mode=integer", "mode=fit"))
      assert.are.equal(1, #problems_for("problems=none", "problems=mismatches:4"))
      assert.are.equal(1, #problems_for("out=/b/smoke/smoke.png", "out=/elsewhere.png"))
      assert.are.equal(1, #problems_for("os=Linux", "os=OS X"))
      assert.are.equal(1, #problems_for("llvmpipe", "Apple M2"))
      assert.are.equal(1, #problems_for("offset=0,0", "offset=-1,0"))
    end)
  end)

  describe("upscale comparison", function()
    it("accepts an exact 3x upscale filling the window", function()
      local win = grid(upscale(CANVAS, 3, 9, 6, 0, 0))
      local res, p = rc.verify_upscale(CANVAS, win, 3, 0, 0)
      assert.are.same({}, p)
      assert.are.equal(54, res.checked)
      assert.are.equal(0, res.letterbox_checked)
    end)

    it("accepts a 2x upscale with an offset and a black letterbox", function()
      local win = grid(upscale(CANVAS, 2, 9, 6, 1, 1))
      local res, p = rc.verify_upscale(CANVAS, win, 2, 1, 1)
      assert.are.same({}, p)
      assert.are.equal(24, res.checked)
      assert.are.equal(54 - 24, res.letterbox_checked)
    end)

    it("reports one wrong pixel with its position", function()
      local rows = upscale(CANVAS, 3, 9, 6, 0, 0)
      rows[5][8] = { 255, 255, 254 } -- one channel off by one, in the white block
      local res, p = rc.verify_upscale(CANVAS, grid(rows), 3, 0, 0)
      assert.are.equal(1, res.mismatches)
      assert.are.same({ 7, 4 }, res.first)
      assert.are.equal(1, #p)
      assert.is_truthy(p[1]:find("1 window pixel(s) differ from the canvas, first at 7,4", 1, true))
    end)

    it("reports a non-black letterbox pixel", function()
      local rows = upscale(CANVAS, 2, 9, 6, 1, 1)
      rows[6][9] = { 0, 0, 1 }
      local res, p = rc.verify_upscale(CANVAS, grid(rows), 2, 1, 1)
      assert.are.equal(1, res.letterbox_bad)
      assert.are.equal(1, #p)
    end)

    it("rejects a wrong size, a wrong offset and a non-integer scale", function()
      local win = grid(upscale(CANVAS, 3, 9, 6, 0, 0))
      local _, p = rc.verify_upscale(CANVAS, win, 4, 0, 0)
      assert.are.equal(1, #p)
      assert.is_truthy(p[1]:find("does not fit the window 9x6", 1, true))
      _, p = rc.verify_upscale(CANVAS, win, 3, 1, 0)
      assert.are.equal(1, #p)
      _, p = rc.verify_upscale(CANVAS, win, 1.5, 0, 0)
      assert.is_truthy(p[1]:find("not a positive integer", 1, true))
      -- Checked at the wrong scale (larger or smaller), the window fits but
      -- the pixels or the letterbox are wrong.
      local win2 = grid(upscale(CANVAS, 2, 9, 6, 0, 0))
      _, p = rc.verify_upscale(CANVAS, win2, 3, 0, 0)
      assert.is_true(#p > 0)
      local res
      res, p = rc.verify_upscale(CANVAS, grid(upscale(CANVAS, 3, 9, 6, 0, 0)), 2, 0, 0)
      assert.is_true(res.mismatches > 0 or res.letterbox_bad > 0)
      assert.is_true(#p > 0)
    end)
  end)

  describe("committed captures", function()
    it("every in-game capture under docs/art is named after its real size", function()
      local files = fs.list_files("docs/art", "/ingame%-[^/]*%.png$")
      assert.is_true(#files > 0)
      for _, path in ipairs(files) do
        local name, why = rc.parse_name(path)
        assert.is_truthy(name, why)
        local bytes = assert(fs.read(path))
        local w, h = rc.png_dims(bytes)
        assert.are.same({ name.w, name.h }, { w, h }, path)
        if name.kind == "canvas" then
          assert.are.same({ rc.CANVAS_W, rc.CANVAS_H }, { w, h }, path)
        end
      end
    end)
  end)
end)
