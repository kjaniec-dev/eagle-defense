-- Deterministic atlas builder for source-defined pixel art (G3-D1).
--
-- Pure Lua (no `love`): `read(path)` returns the text of a repo-relative
-- file. The sources under art/ are data-only and are decoded with
-- src/core/serialize.decode, never executed. The result is, per atlas, a
-- palette-indexed grid plus the quad metadata that the runtime loads from
-- assets/sprites/<atlas>.lua. tools/build_sprites (LÖVE) turns the grid into
-- the PNG and compares decoded RGBA with the committed atlas (--check).

local serialize = require("src.core.serialize")
local spritec = require("tools.lib.spritec")

local M = {}

M.FORMAT = 1
M.GAP = 1 -- transparent pixels between packed sprites
M.ALIGN = 8 -- atlas height is rounded up to a multiple of this

local function decode(read, path)
  local text = read(path)
  if not text then
    error("artbuild: cannot read " .. path, 0)
  end
  local v, err = serialize.decode(text)
  if not v then
    error("artbuild: " .. path .. ": " .. tostring(err), 0)
  end
  return v
end

function M.load_palette(read)
  return spritec.parse_gpl(assert(read("art/palette.gpl"), "art/palette.gpl missing"))
end

-- Compiles one source into a list of images
-- { name, variant, dir, frame, grid } in a fixed order, plus its entry for
-- the quad metadata (without positions). `read` is needed only by "blender"
-- sources, whose pixels come from a generated data file.
function M.compile_source(def, pal, mats, read)
  local images = {}
  local info = {
    kind = def.kind,
    class = def.class,
    w = def.w,
    h = def.h,
    frames = def.frames or 1,
    dirs = def.dirs ~= false,
    variants = {},
  }
  if def.kind == "role" then
    local outline = spritec.idx(pal, def.outline or "void")
    local dirs = info.dirs and spritec.DIRS or { "up" }
    for _, vname in ipairs(def.variant_order) do
      local slots = spritec.slots(def.variants[vname], mats)
      info.variants[#info.variants + 1] = vname
      for _, dir in ipairs(dirs) do
        for f = 0, info.frames - 1 do
          local g = spritec.compile_role(def, slots, outline, dir, f)
          if g.w ~= def.w and g.w ~= def.h then
            error(("%s: compiled size %dx%d"):format(def.name, g.w, g.h), 0)
          end
          images[#images + 1] = { name = def.name, variant = vname, dir = dir, frame = f, grid = g }
        end
      end
    end
    if def.anchors then
      info.anchors = {}
      for aname, p in pairs(def.anchors) do
        local per = {}
        for _, dir in ipairs(dirs) do
          local x, y = spritec.rotate_point(p[1], p[2], def.w, def.h, dir)
          per[dir] = { x, y }
        end
        info.anchors[aname] = per
      end
    end
  elseif def.kind == "blender" then
    -- Rendered in Blender (art/blender/*.py) and quantised to a material +
    -- tone grid per variant (= hit stage), direction and frame; mapped here
    -- onto the variant's palette ramps with the standard outline
    -- (tools/lib/blender_ab.grid). The variant name selects the stage.
    local blender_ab = require("tools.lib.blender_ab")
    local data = decode(read, def.data)
    local outline = spritec.idx(pal, def.outline or "void")
    for _, vname in ipairs(def.variant_order) do
      local slots = spritec.slots(def.variants[vname], mats)
      local stage = data.stages[vname] or error(def.name .. ": no rendered stage " .. vname, 0)
      info.variants[#info.variants + 1] = vname
      for _, dir in ipairs(spritec.DIRS) do
        for f = 0, info.frames - 1 do
          local entry = stage[dir] and stage[dir][f + 1]
            or error(("%s: no render for %s %s frame %d"):format(def.name, vname, dir, f), 0)
          local g = blender_ab.grid(entry, slots, outline)
          images[#images + 1] = { name = def.name, variant = vname, dir = dir, frame = f, grid = g }
        end
      end
    end
    if def.anchors then
      info.anchors = {}
      for aname, p in pairs(def.anchors) do
        local per = {}
        for _, dir in ipairs(spritec.DIRS) do
          local x, y = spritec.rotate_point(p[1], p[2], def.w, def.h, dir)
          per[dir] = { x, y }
        end
        info.anchors[aname] = per
      end
    end
  elseif def.kind == "direct" then
    info.dirs = false
    for _, vname in ipairs(def.variant_order) do
      local img = def.variants[vname]
      local layers = img.layers or { img }
      local g = spritec.new_grid(def.w, def.h, 0)
      for _, layer in ipairs(layers) do
        local s = spritec.compile_direct(layer, pal)
        spritec.blit(g, s, layer.at and layer.at[1] or 0, layer.at and layer.at[2] or 0)
      end
      info.variants[#info.variants + 1] = vname
      images[#images + 1] = { name = def.name, variant = vname, dir = "up", frame = 0, grid = g }
    end
    if def.anchors then
      info.anchors = {}
      for aname, p in pairs(def.anchors) do
        info.anchors[aname] = { up = { p[1], p[2] } }
      end
    end
  else
    error("artbuild: unknown source kind " .. tostring(def.kind), 0)
  end
  return images, info
end

-- Generators for "genset" sources: module name -> tools/lib/artgen/<module>.
M.GENERATORS = { terrain = true, envterrain = true, fx = true, ui = true, items = true }

-- Compiles one entry of a "genset" source (G3 R2): a procedural generator
-- (tools/lib/artgen/<module>.lua, deterministic) fed with the entry's data.
-- Returns images in the generator's order and the sprite's metadata.
-- Every image of one sprite has the entry's size; frames are 0-based and
-- contiguous per variant.
function M.compile_gen(entry, pal, class, built)
  local mod, fn = tostring(entry.gen):match("^(%w+)%.([%w_]+)$")
  if not mod or not M.GENERATORS[mod] then
    error(("%s: unknown generator %s"):format(tostring(entry.name), tostring(entry.gen)), 0)
  end
  local gen = require("tools.lib.artgen." .. mod)[fn]
  if not gen then
    error(("%s: unknown generator %s"):format(entry.name, entry.gen), 0)
  end
  local ctx = {
    pal = pal,
    built = built,
    P = function(name)
      return spritec.idx(pal, name)
    end,
  }
  local produced = gen(entry, ctx)
  local images, variants, frames, seen = {}, {}, {}, {}
  for _, im in ipairs(produced) do
    if im.grid.w ~= entry.w or im.grid.h ~= entry.h then
      error(
        ("%s/%s/%d: size %dx%d, expected %dx%d"):format(
          entry.name,
          im.variant,
          im.frame,
          im.grid.w,
          im.grid.h,
          entry.w,
          entry.h
        ),
        0
      )
    end
    if not frames[im.variant] then
      variants[#variants + 1] = im.variant
      frames[im.variant] = 0
    end
    local key = im.variant .. "/" .. im.frame
    if seen[key] then
      error(("%s: duplicate image %s"):format(entry.name, key), 0)
    end
    seen[key] = true
    frames[im.variant] = math.max(frames[im.variant], im.frame + 1)
    images[#images + 1] =
      { name = entry.name, variant = im.variant, dir = "up", frame = im.frame, grid = im.grid }
  end
  local count = frames[variants[1]]
  for _, v in ipairs(variants) do
    for f = 0, frames[v] - 1 do
      if not seen[v .. "/" .. f] then
        error(("%s: variant %s lacks frame %d"):format(entry.name, v, f), 0)
      end
    end
    if frames[v] ~= count then
      error(("%s: variants have different frame counts"):format(entry.name), 0)
    end
  end
  local info = {
    kind = "gen",
    class = entry.class or class,
    terrain = (entry.class or class) == "terrain" or (entry.class or class) == "decal" or nil,
    w = entry.w,
    h = entry.h,
    frames = count,
    dirs = false,
    variants = variants,
  }
  return images, info
end

-- Shelf packer: images in order, left to right, `width` px wide rows.
local function pack(images, width)
  local x, y, row_h = 0, 0, 0
  for _, im in ipairs(images) do
    local w, h = im.grid.w, im.grid.h
    if x > 0 and x + w > width then
      x, y, row_h = 0, y + row_h + M.GAP, 0
    end
    im.x, im.y = x, y
    x = x + w + M.GAP
    if h > row_h then
      row_h = h
    end
  end
  local height = y + row_h
  height = math.ceil(height / M.ALIGN) * M.ALIGN
  return height
end

-- Builds every atlas listed in art/src/atlases.lua. Returns
-- { palette, atlases = { [name] = { grid, meta, images } }, order = { names } }.
function M.build(read)
  local pal = M.load_palette(read)
  local mats = spritec.materials(decode(read, "art/src/materials.lua"), pal)
  local spec = decode(read, "art/src/atlases.lua")
  local out = { palette = pal, materials = mats, atlases = {}, order = {} }
  if read("art/src/hue_exceptions.lua") then
    out.hue_exceptions = decode(read, "art/src/hue_exceptions.lua")
  end
  for _, aname in ipairs(spec.order) do
    local a = spec.atlases[aname]
    local images, sprites, sources = {}, {}, {}
    local subset
    for _, src in ipairs(a.sources) do
      local def = decode(read, "art/src/" .. src)
      sources[#sources + 1] = "art/src/" .. src
      local list = {}
      if def.kind == "genset" then
        subset = def.subset or subset
        for _, entry in ipairs(def.sprites) do
          local imgs, info = M.compile_gen(entry, pal, def.class, out.atlases)
          list[#list + 1] = { name = entry.name, imgs = imgs, info = info }
        end
      else
        local imgs, info = M.compile_source(def, pal, mats, read)
        list[1] = { name = def.name, imgs = imgs, info = info }
      end
      for _, it in ipairs(list) do
        if sprites[it.name] then
          error("artbuild: duplicate sprite " .. it.name, 0)
        end
        it.info.source = "art/src/" .. src
        sprites[it.name] = it.info
        for _, im in ipairs(it.imgs) do
          images[#images + 1] = im
        end
      end
    end
    local height = pack(images, a.width)
    local grid = spritec.new_grid(a.width, height, 0)
    for _, im in ipairs(images) do
      spritec.blit(grid, im.grid, im.x, im.y)
      local info = sprites[im.name]
      info.rects = info.rects or {}
      local vt = info.rects[im.variant] or {}
      info.rects[im.variant] = vt
      local dt = vt[im.dir] or {}
      vt[im.dir] = dt
      dt[im.frame + 1] = { im.x, im.y }
    end
    local meta = {
      format = M.FORMAT,
      image = "assets/sprites/" .. aname .. ".png",
      width = a.width,
      height = height,
      sources = sources,
      sprites = sprites,
    }
    out.atlases[aname] = { grid = grid, meta = meta, images = images, spec = a, subset = subset }
    out.order[#out.order + 1] = aname
  end
  return out
end

-- Text of assets/sprites/<atlas>.lua (canonical, data-only).
function M.meta_text(meta)
  return "-- GENERATED by `love tools/build_sprites` from art/src (G3-D1). Do not edit.\n"
    .. "-- Data only: loaded with src/core/serialize.decode.\n"
    .. serialize.encode(meta)
end

-- Text of assets/sprites/palette.lua: the master palette for the runtime
-- (src/render/palette.lua), in palette index order. Data only.
function M.palette_text(pal)
  local colors = {}
  for i, c in ipairs(pal.colors) do
    colors[i] = { c.name, c.r, c.g, c.b }
  end
  return "-- GENERATED by `love tools/build_sprites` from art/palette.gpl (G3). Do not edit.\n"
    .. "-- Data only: loaded with src/core/serialize.decode.\n"
    .. serialize.encode({ format = 1, colors = colors })
end

-- RGBA bytes of a palette-indexed grid (index 0 = transparent black).
function M.rgba(grid, pal)
  local out = {}
  for i = 1, grid.w * grid.h do
    local v = grid.px[i]
    if v == 0 then
      out[i] = { 0, 0, 0, 0 }
    else
      local c = pal.colors[v]
      out[i] = { c.r, c.g, c.b, 255 }
    end
  end
  return out
end

return M
