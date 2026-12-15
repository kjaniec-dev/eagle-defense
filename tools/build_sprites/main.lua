-- G3 asset builder (G3-D1, G3_PLAN §8.1, clarification C6). Run from the
-- repo root:
--
--   love tools/build_sprites                 rebuild assets/sprites/* from art/
--   love tools/build_sprites --check         rebuild in memory; compare DECODED
--                                            RGBA and the quad metadata with the
--                                            committed files; apply the art rules
--   love tools/build_sprites --sheet <dir>   review sheets (1x, 3x, 6x)
--   love tools/build_sprites --preview <dir> animation previews (APNG + strips)
--   love tools/build_sprites --ab <dir>      G3 R1 Blender A/B: blind sheet + metrics
--   love tools/build_sprites --compare <before-root> <dir>
--                                            before/after sheets; <before-root>
--                                            holds an older art/ tree, e.g.
--                                            `git archive 594b58a art | tar -x -C build/before`
--
-- The build logic is pure Lua (tools/lib/artbuild.lua, spritec.lua,
-- artrules.lua, artsheet.lua); this file only does PNG encoding/decoding
-- and file I/O. Exit status 0 = OK, 1 = failure.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua;" .. package.path

local artbuild = require("tools.lib.artbuild")
local artrules = require("tools.lib.artrules")
local lightlut = require("tools.lib.lightlut")
local serialize = require("src.core.serialize")

local function read(path)
  local f = io.open(ROOT .. "/" .. path, "rb")
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  return s
end

local function write_abs(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
end

local function write(path, bytes)
  local f = assert(io.open(ROOT .. "/" .. path, "wb"))
  f:write(bytes)
  f:close()
end

-- Palette-indexed grid -> ImageData (RGBA8). `zoom` is an integer upscale.
local function to_imagedata(grid, pal, zoom, bg)
  zoom = zoom or 1
  local img = love.image.newImageData(grid.w * zoom, grid.h * zoom, "rgba8")
  local colors = pal.colors
  img:mapPixel(function(x, y)
    local v = grid.px[math.floor(y / zoom) * grid.w + math.floor(x / zoom) + 1]
    if v == 0 then
      if bg then
        return bg[1], bg[2], bg[3], 1
      end
      return 0, 0, 0, 0
    end
    local c = colors[v]
    return c.r / 255, c.g / 255, c.b / 255, 1
  end)
  return img
end

local function png_bytes(img)
  return img:encode("png"):getString()
end

local function rgba_hash(img)
  return love.data.encode("string", "hex", love.data.hash("sha256", img:getString()))
end

-- Decoded comparison of a committed PNG with the in-memory grid.
local function compare_png(path, grid, pal)
  local bytes = read(path)
  if not bytes then
    return { path .. ": missing (run `love tools/build_sprites`)" }
  end
  local ok, img = pcall(love.image.newImageData, love.filesystem.newFileData(bytes, path))
  if not ok then
    return { path .. ": cannot decode PNG: " .. tostring(img) }
  end
  if img:getWidth() ~= grid.w or img:getHeight() ~= grid.h then
    return {
      ("%s: size %dx%d, rebuilt %dx%d"):format(
        path,
        img:getWidth(),
        img:getHeight(),
        grid.w,
        grid.h
      ),
    }
  end
  local expect = to_imagedata(grid, pal)
  local diff, first = 0, nil
  for y = 0, grid.h - 1 do
    for x = 0, grid.w - 1 do
      local r1, g1, b1, a1 = img:getPixel(x, y)
      local r2, g2, b2, a2 = expect:getPixel(x, y)
      local q = function(v)
        return math.floor(v * 255 + 0.5)
      end
      if q(r1) ~= q(r2) or q(g1) ~= q(g2) or q(b1) ~= q(b2) or q(a1) ~= q(a2) then
        diff = diff + 1
        first = first or ("(%d,%d)"):format(x, y)
      end
    end
  end
  if diff > 0 then
    return {
      ("%s: %d decoded RGBA pixel(s) differ from the rebuild, first at %s"):format(
        path,
        diff,
        first
      ),
    }
  end
  return {}, rgba_hash(img)
end

local function cmd_build()
  local out = artbuild.build(read)
  write("assets/sprites/palette.lua", artbuild.palette_text(out.palette))
  for _, name in ipairs(out.order) do
    local a = out.atlases[name]
    local img = to_imagedata(a.grid, out.palette)
    write("assets/sprites/" .. name .. ".png", png_bytes(img))
    write("assets/sprites/" .. name .. ".lua", artbuild.meta_text(a.meta))
    print(
      ("build_sprites: %s %dx%d, %d images, rgba sha256 %s"):format(
        name,
        a.grid.w,
        a.grid.h,
        #a.images,
        rgba_hash(img)
      )
    )
  end
  -- the palette-ramp light LUT (R3, C2): 48 x 8, every texel a palette colour
  local lut = to_imagedata(lightlut.build(read(lightlut.PATH), out.palette), out.palette)
  write(lightlut.OUT, png_bytes(lut))
  print(("build_sprites: light_lut 48x8, rgba sha256 %s"):format(rgba_hash(lut)))
  return 0
end

local function cmd_check()
  local out = artbuild.build(read)
  local problems = {}
  local function add(list)
    for _, p in ipairs(list) do
      problems[#problems + 1] = p
    end
  end
  for _, name in ipairs(out.order) do
    local a = out.atlases[name]
    local png = "assets/sprites/" .. name .. ".png"
    local list, hash = compare_png(png, a.grid, out.palette)
    add(list)
    -- quad metadata: decoded and re-encoded canonically, so formatting or
    -- comment edits do not matter but every value does
    local meta_path = "assets/sprites/" .. name .. ".lua"
    local text = read(meta_path)
    local committed = text and serialize.decode(text)
    if not committed then
      add({ meta_path .. ": missing or not decodable" })
    elseif serialize.encode(committed) ~= serialize.encode(a.meta) then
      add({ meta_path .. ": quad metadata differs from the rebuild" })
    end
    if hash then
      print(
        ("art-check: %s decoded RGBA identical (sha256 %s), metadata identical"):format(name, hash)
      )
    end
    -- Frozen approved baselines (G3_PLAN §18.12): the rebuild itself must
    -- equal the recorded hash, so a source edit cannot slip through by
    -- regenerating the committed atlas too.
    local frozen = a.spec and a.spec.frozen_rgba_sha256
    if frozen then
      local rebuilt = rgba_hash(to_imagedata(a.grid, out.palette))
      if rebuilt ~= frozen then
        add({
          ("%s: rebuilt RGBA sha256 %s differs from the frozen approved baseline %s"):format(
            name,
            rebuilt,
            frozen
          ),
        })
      else
        print(("art-check: %s matches the frozen approved baseline"):format(name))
      end
    end
  end
  local lut_list, lut_hash =
    compare_png(lightlut.OUT, lightlut.build(read(lightlut.PATH), out.palette), out.palette)
  add(lut_list)
  if lut_hash then
    print(("art-check: light_lut decoded RGBA identical (sha256 %s)"):format(lut_hash))
  end
  local ptext = read("assets/sprites/palette.lua")
  local pdec = ptext and serialize.decode(ptext)
  if
    not pdec
    or serialize.encode(pdec)
      ~= serialize.encode(assert(serialize.decode(artbuild.palette_text(out.palette))))
  then
    add({ "assets/sprites/palette.lua: missing or differs from art/palette.gpl" })
  end
  local report = artrules.check(out)
  add(report.problems)
  for _, line in ipairs(report.lines) do
    print("art-check: " .. line)
  end
  local environments = require("tools.lib.environment_art").check(out, read(lightlut.PATH))
  add(environments.problems)
  for _, line in ipairs(environments.lines) do
    print("art-check: " .. line)
  end
  if #problems > 0 then
    for _, p in ipairs(problems) do
      io.stderr:write("art-check: FAIL ", p, "\n")
    end
    io.stderr:write(("art-check: %d problem(s)\n"):format(#problems))
    return 1
  end
  print("art-check: OK")
  return 0
end

local function cmd_sheet(dir)
  local artsheet = require("tools.lib.artsheet")
  local out = artbuild.build(read)
  for _, s in ipairs(artsheet.sheets(out)) do
    for _, zoom in ipairs(s.zooms) do
      local path = ("%s/%s-%dx.png"):format(dir, s.name, zoom)
      local f = assert(io.open(path, "wb"))
      f:write(png_bytes(to_imagedata(s.grid, out.palette, zoom)))
      f:close()
      print("sheet: " .. path)
    end
  end
  return 0
end

local function cmd_preview(dir)
  local artsheet = require("tools.lib.artsheet")
  local apng = require("tools.lib.apng")
  local out = artbuild.build(read)
  for _, anim in ipairs(artsheet.animations(out)) do
    local frames = {}
    for i, g in ipairs(anim.frames) do
      frames[i] = png_bytes(to_imagedata(g, out.palette, anim.zoom))
    end
    local path = ("%s/%s.apng.png"):format(dir, anim.name)
    local f = assert(io.open(path, "wb"))
    f:write(apng.assemble(frames, anim.delay_num, anim.delay_den))
    f:close()
    print("preview: " .. path)
    local strip = artsheet.strip(anim)
    local spath = ("%s/%s-strip.png"):format(dir, anim.name)
    local sf = assert(io.open(spath, "wb"))
    sf:write(png_bytes(to_imagedata(strip, out.palette, anim.zoom)))
    sf:close()
    print("preview: " .. spath)
  end
  return 0
end

-- Before/after comparison sheets (G3 R1 fix pass).
local function cmd_compare(before_root, dir)
  local artsheet = require("tools.lib.artsheet")
  local after = artbuild.build(read)
  local before = artbuild.build(function(path)
    local f = io.open(before_root .. "/" .. path, "rb")
    if not f then
      return nil
    end
    local s = f:read("*a")
    f:close()
    return s
  end)
  for _, aname in ipairs(after.order) do
    if not before.atlases[aname] then
      goto continue
    end
    local sheets = {
      {
        name = aname .. "-before-after",
        grid = artsheet.compare(before, after, aname),
        zooms = { 1, 3 },
      },
      {
        name = aname .. "-before-after-closeup",
        grid = artsheet.compare(before, after, aname, { closeup = true }),
        zooms = { 8 },
      },
    }
    for _, s in ipairs(sheets) do
      for _, zoom in ipairs(s.zooms) do
        local path = ("%s/%s-%dx.png"):format(dir, s.name, zoom)
        local f = assert(io.open(path, "wb"))
        f:write(png_bytes(to_imagedata(s.grid, after.palette, zoom)))
        f:close()
        print("compare: " .. path)
      end
    end
    ::continue::
  end
  return 0
end

-- Cells of an arena (src/sim/level, read only): config arenas through the
-- G1 loader, level-format arenas from levels/arenas/.
local function arena_cells(name)
  local level = require("src.sim.level")
  local built = level.load_arena(name, function(n)
    return read("levels/arenas/" .. n .. ".lua")
  end)
  local cells = {}
  for i, v in ipairs(built.cells) do
    cells[i] = v
  end
  return cells
end

-- G3 R2 terrain scenes: the classification frame of each arena (terrain
-- cache + animated layer + canopy) composed on the CPU from the same
-- operation plan the game runs (src/render/terrain_plan.lua).
local function cmd_terrain(dir)
  local terrainsheet = require("tools.lib.terrainsheet")
  local out = artbuild.build(read)
  for _, name in ipairs({ "g1_arena", "g2_terrain" }) do
    local cells = arena_cells(name)
    local g = terrainsheet.field(out, cells, cells, 0)
    for _, zoom in ipairs({ 1, 3 }) do
      local path = ("%s/terrain-%s-%dx.png"):format(dir, name, zoom)
      write_abs(path, png_bytes(to_imagedata(g, out.palette, zoom)))
      print("terrain: " .. path)
    end
  end
  return 0
end

-- Side-by-side comparison of two equally sized PNGs (G3 R2 before/after):
-- left and right with a 4 px gap and a label row; written at 1x and 2x.
local function cmd_sidebyside(out_base, left, right, lname, rname)
  local pixfont = require("tools.lib.pixfont")
  local function load(path)
    local f = assert(io.open(path, "rb"), "cannot read " .. path)
    local bytes = f:read("*a")
    f:close()
    return love.image.newImageData(love.filesystem.newFileData(bytes, path))
  end
  local a, b = load(left), load(right)
  local w, h = a:getWidth(), a:getHeight()
  assert(b:getWidth() == w and b:getHeight() == h, "sidebyside: sizes differ")
  local img = love.image.newImageData(2 * w + 4, h + 12, "rgba8")
  img:mapPixel(function()
    return 10 / 255, 9 / 255, 16 / 255, 1
  end)
  img:paste(a, 0, 12, 0, 0, w, h)
  img:paste(b, w + 4, 12, 0, 0, w, h)
  local function label(s, x)
    pixfont.draw(function(px, py)
      img:setPixel(px, py, 221 / 255, 230 / 255, 244 / 255, 1)
    end, s:upper(), x, 3, "small", { color = 1 })
  end
  label(lname, 2)
  label(rname, w + 6)
  for _, zoom in ipairs({ 1, 2 }) do
    local out = img
    if zoom > 1 then
      out = love.image.newImageData(img:getWidth() * zoom, img:getHeight() * zoom, "rgba8")
      out:mapPixel(function(x, y)
        return img:getPixel(math.floor(x / zoom), math.floor(y / zoom))
      end)
    end
    local path = ("%s-%dx.png"):format(out_base, zoom)
    write_abs(path, png_bytes(out))
    print("sidebyside: " .. path)
  end
  return 0
end

-- G3 R2 review sheets and animation previews (tools/lib/r2sheet.lua).
local function cmd_r2(dir)
  local r2sheet = require("tools.lib.r2sheet")
  local apng = require("tools.lib.apng")
  local out = artbuild.build(read)
  local sheets = {
    { "r2-terrain-field", r2sheet.terrain_field(out, 0), { 1, 3 } },
    { "r2-destruction-masks", r2sheet.masks(out), { 1, 4 } },
    { "r2-projectiles", r2sheet.projectiles(out), { 1, 4 } },
  }
  for _, s in ipairs(sheets) do
    for _, zoom in ipairs(s[3]) do
      local path = ("%s/%s-%dx.png"):format(dir, s[1], zoom)
      write_abs(path, png_bytes(to_imagedata(s[2], out.palette, zoom)))
      print("r2: " .. path)
    end
  end
  for _, anim in ipairs(r2sheet.animations(out)) do
    local frames = {}
    for i, g in ipairs(anim.frames) do
      frames[i] = png_bytes(to_imagedata(g, out.palette, anim.zoom))
    end
    local path = ("%s/preview/%s.apng.png"):format(dir, anim.name)
    write_abs(path, apng.assemble(frames, anim.delay_num, anim.delay_den))
    print("r2: " .. path)
    -- contact sheet: at most 16 evenly spaced frames, 8 per row
    local n = #anim.frames
    local step = math.max(1, math.ceil(n / 16))
    local picks = {}
    for i = 1, n, step do
      picks[#picks + 1] = anim.frames[i]
    end
    local f1 = picks[1]
    local cols = math.min(8, #picks)
    local rows = math.ceil(#picks / cols)
    local sheet = {
      w = cols * (f1.w + 2) - 2,
      h = rows * (f1.h + 2) - 2,
      px = {},
    }
    for i = 1, sheet.w * sheet.h do
      sheet.px[i] = 1
    end
    for k, g in ipairs(picks) do
      local ox = ((k - 1) % cols) * (f1.w + 2)
      local oy = math.floor((k - 1) / cols) * (f1.h + 2)
      for y = 1, g.h - 1 do -- row 0 is the palette row of the APNG frames
        for x = 0, g.w - 1 do
          sheet.px[(oy + y) * sheet.w + ox + x + 1] = g.px[y * g.w + x + 1]
        end
      end
    end
    local spath = ("%s/preview/%s-frames.png"):format(dir, anim.name)
    write_abs(spath, png_bytes(to_imagedata(sheet, out.palette, 3)))
    print("r2: " .. spath)
  end
  return 0
end

-- Whole atlases enlarged on a neutral background (quick visual check).
local function cmd_atlas_view(dir, zoom)
  local out = artbuild.build(read)
  for _, name in ipairs(out.order) do
    local a = out.atlases[name]
    local path = ("%s/atlas-%s-%dx.png"):format(dir, name, zoom)
    write_abs(path, png_bytes(to_imagedata(a.grid, out.palette, zoom, { 0.3, 0.32, 0.36 })))
    print("atlas: " .. path)
  end
  return 0
end

-- G3 R1 Blender MCP A/B (G3_PLAN §8.2): blind sheet + objective metrics.
local function cmd_ab(dir)
  local blender_ab = require("tools.lib.blender_ab")
  local spritec = require("tools.lib.spritec")
  local out = artbuild.build(read)
  local pal, mats = out.palette, out.materials
  local labels = blender_ab.labels("eagle-defense g3 r1 blind a/b")
  local rows, report = {}, {}
  local units = out.atlases.units.meta.sprites
  for _, subj in ipairs(blender_ab.SUBJECTS) do
    local text = assert(read("art/blender/ab-r1/" .. subj.name .. ".lua"), "missing R1 A/B data")
    local data = assert(serialize.decode(text))
    local def = assert(serialize.decode(assert(read(units[subj.name].source))))
    local slots = spritec.slots(def.variants[subj.variant], mats)
    local outline = spritec.idx(pal, def.outline or "void")
    local sets = {
      hand = blender_ab.hand(out, subj.name, subj.variant),
      blender = blender_ab.candidate(data, slots, outline),
    }
    local others = {}
    for name, info in pairs(units) do
      if info.class == "tank" and name ~= subj.name then
        others[#others + 1] = blender_ab.hand(out, name, info.variants[1])
      end
    end
    for _, which in ipairs({ "hand", "blender" }) do
      local m = blender_ab.measure(sets[which], others, pal, mats.outline)
      report[#report + 1] = (
        "%s %s: direction max %d px (total %d), light r min %.3f (%d dirs/frames not lit"
        .. " top-left), IoU vs other designs max %.3f, frames keep silhouette %s"
      ):format(
        subj.name,
        which,
        m.dir_max,
        m.dir_total,
        m.light_min,
        m.light_bad,
        m.iou_max,
        tostring(m.frames_ok)
      )
    end
    local l = labels[subj.name]
    rows[#rows + 1] = { X = sets[l.X], Y = sets[l.Y] }
    report[#report + 1] = ("%s key: X = %s, Y = %s"):format(subj.name, l.X, l.Y)
  end
  local sheet = blender_ab.sheet(pal, rows)
  for _, zoom in ipairs({ 1, 3, 6 }) do
    local path = ("%s/ab-blind-%dx.png"):format(dir, zoom)
    local f = assert(io.open(path, "wb"))
    f:write(png_bytes(to_imagedata(sheet, pal, zoom)))
    f:close()
    print("ab: " .. path)
  end
  local key = assert(io.open(dir .. "/AB-KEY-open-after-choosing.txt", "wb"))
  key:write(table.concat(report, "\n") .. "\n")
  key:close()
  for _, line in ipairs(report) do
    print("ab: " .. line)
  end
  return 0
end

function love.run()
  local args = love.arg.parseGameArguments(arg)
  local status = 1
  local ok, err = pcall(function()
    if args[1] == "--check" then
      status = cmd_check()
    elseif args[1] == "--sheet" then
      status = cmd_sheet(assert(args[2], "usage: --sheet <dir>"))
    elseif args[1] == "--sidebyside" then
      status = cmd_sidebyside(args[2], args[3], args[4], args[5] or "BEFORE", args[6] or "AFTER")
    elseif args[1] == "--r2" then
      status = cmd_r2(assert(args[2], "usage: --r2 <dir>"))
    elseif args[1] == "--atlas-view" then
      status =
        cmd_atlas_view(assert(args[2], "usage: --atlas-view <dir> [zoom]"), tonumber(args[3]) or 4)
    elseif args[1] == "--terrain" then
      status = cmd_terrain(assert(args[2], "usage: --terrain <dir>"))
    elseif args[1] == "--ab" then
      status = cmd_ab(assert(args[2], "usage: --ab <dir>"))
    elseif args[1] == "--compare" then
      status = cmd_compare(
        assert(args[2], "usage: --compare <before-root> <dir>"),
        assert(args[3], "usage: --compare <before-root> <dir>")
      )
    elseif args[1] == "--preview" then
      status = cmd_preview(assert(args[2], "usage: --preview <dir>"))
    elseif args[1] == nil then
      status = cmd_build()
    else
      error("unknown argument " .. tostring(args[1]))
    end
  end)
  if not ok then
    io.stderr:write("build_sprites: ", tostring(err), "\n")
    status = 1
  end
  return function()
    return status
  end
end
