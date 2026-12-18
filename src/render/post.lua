-- The post stack (G3_PLAN §10, clarifications C2, C3, C5; R3). LÖVE
-- adapter: it owns the shade, light, emissive and bloom canvases and the
-- R3 shaders (src/render/shaders/*.glsl, contracts in
-- docs/shaders/CONTRACTS.md and src/render/shaders/<name>.lua) and turns
-- one frame's unlit world canvas into screen.canvas:
--
--   lights on   shade   tank shadow masks (lighten); forest cells zeroed
--               light   neutral 128; battlefield = ambient; light stamps
--                       (add), partial sources under a forest stencil
--               composite  world -> screen.canvas (replace): the ONLY place
--                       light is applied (C2)
--   lights off  blit    world -> screen.canvas (replace); the void
--                       checkerboard shadows are then in the world canvas
--   bloom on    emissive stamps -> blur H -> blur V -> 1/8 down -> add
--               (capped, scissored to the battlefield)
--
-- `post.executed` lists the passes that ran in the frame; `post.fallbacks`
-- lists requested passes that could not run (a shader that failed to
-- compile). A shader-on run with a fallback is a failure (C5); fallbacks
-- are only ever tested on purpose with --fault=bad-shader:<name>.
-- Every canvas is created with dpiscale = 1, nearest filtering and clamp
-- (TECHNICAL_DESIGN §2, tools/check_dpi.lua).

local pres = require("config.presentation")
local lighting = require("config.lighting")
local lights_mod = require("src.render.lights")

local M = {}

M.SHADERS = { "composite", "bloom_blur", "bloom_down", "bloom_add" }
M.BLOOM = { "bloom_blur", "bloom_down", "bloom_add" }
M.LUT = pres.ENVIRONMENTS.classic.lut
M.LIGHT_W, M.LIGHT_H = 320, 180
M.EMIT_W, M.EMIT_H = 160, 90
M.EIGHTH_W, M.EIGHTH_H = 80, 45
M.NEUTRAL = 128
M.STEP = 32
-- An invalid source substituted by --fault=bad-shader:<name> (C5).
M.BAD_SOURCE = "vec4 effect(vec4 c, Image t, vec2 uv, vec2 sc) { this is not glsl }"

local function settings_new(opts)
  opts = opts or {}
  return {
    lights = opts.lights ~= false,
    bloom = opts.bloom ~= false,
    crt = opts.crt == true,
    preset = opts.preset or lighting.default,
  }
end
M.settings = settings_new

-- Reads a shader source (love.filesystem by default).
local function read_source(name, read)
  read = read or function(path)
    return love.filesystem.read(path)
  end
  return read("src/render/shaders/" .. name .. ".glsl")
end

-- Compiles one shader under pcall. Returns shader or nil, error text.
function M.compile(lg, name, opts)
  opts = opts or {}
  local src
  if opts.faults and opts.faults[name] then
    src = M.BAD_SOURCE
  else
    src = read_source(name, opts.read)
  end
  if not src then
    return nil, "cannot read src/render/shaders/" .. name .. ".glsl"
  end
  local ok, sh = pcall(lg.newShader, src)
  if not ok then
    return nil, tostring(sh)
  end
  return sh
end

-- A new post stack. opts: { faults = { <shader name> = true } } (debug
-- fault injection), read (source reader for tests). Shaders are compiled
-- on first use (M.shaders_ready); a failure is logged with the GLSL error
-- and disables that pass.
function M.new(opts)
  opts = opts or {}
  local post = {
    opts = opts,
    compiled = false,
    executed = {},
    fallbacks = {},
    frames = 0,
    shaders = {},
    errors = {},
    stamps = {},
    estamps = {},
    extra_stamps = {},
    shadow_masks = {},
    ls = lights_mod.new(),
  }
  return post
end

-- Compiles every post shader once (first lit or bloom frame).
function M.shaders_ready(post)
  if post.compiled then
    return
  end
  post.compiled = true
  local lg = love.graphics
  for _, name in ipairs(M.SHADERS) do
    local sh, err = M.compile(lg, name, post.opts)
    post.shaders[name] = sh
    if not sh then
      post.errors[name] = err
      print(("post: shader %s disabled (fallback): %s"):format(name, err))
    end
  end
end

local function canvas(lg, w, h, opts)
  local c = lg.newCanvas(w, h, { dpiscale = 1, format = opts and opts.format or "rgba8" })
  c:setFilter("nearest", "nearest")
  c:setWrap("clamp", "clamp")
  return c
end

local function ensure(post, lg)
  if post.light then
    return
  end
  post.shade = canvas(lg, pres.CANVAS_W, pres.CANVAS_H)
  post.light = canvas(lg, M.LIGHT_W, M.LIGHT_H)
  post.emissive = canvas(lg, M.EMIT_W, M.EMIT_H)
  post.bloom_a = canvas(lg, M.EMIT_W, M.EMIT_H)
  post.bloom_b = canvas(lg, M.EIGHTH_W, M.EIGHTH_H)
  post.lut = lg.newImage(M.LUT, { dpiscale = 1 })
  post.lut:setFilter("nearest", "nearest")
  post.lut:setWrap("clamp", "clamp")
  -- every stamp up front (one atlas), and the light canvas's stencil
  -- buffer, so the texture memory of a running game never changes (C7)
  M.stamp_atlas(post, lg)
  M.silhouettes(post, lg)
  local prev = lg.getCanvas()
  lg.setCanvas({ post.light, stencil = true })
  lg.setCanvas(prev)
end

function M.prepare(post, lg)
  M.shaders_ready(post)
  ensure(post, lg)
end

-- Every internal canvas of the post stack with its size in texels (the
-- smoke audits DPI 1 and the texel size).
function M.canvases(post)
  if not post or not post.light then
    return {}
  end
  return {
    { "shade", post.shade, pres.CANVAS_W, pres.CANVAS_H },
    { "light", post.light, M.LIGHT_W, M.LIGHT_H },
    { "emissive", post.emissive, M.EMIT_W, M.EMIT_H },
    { "bloom_a", post.bloom_a, M.EMIT_W, M.EMIT_H },
    { "bloom_b", post.bloom_b, M.EIGHTH_W, M.EIGHTH_H },
  }
end

-- True when the lit path (shade + light + composite) runs this frame.
function M.lights_active(post, settings)
  if not settings.lights then
    return false
  end
  M.shaders_ready(post)
  return post.shaders.composite ~= nil
end

function M.bloom_active(post, settings)
  if not settings.bloom then
    return false
  end
  M.shaders_ready(post)
  for _, name in ipairs(M.BLOOM) do
    if not post.shaders[name] then
      return false
    end
  end
  return true
end

-- Stamp texels. Light: R = level * 32 / 255, alpha 0 (blend add keeps the
-- canvas alpha). Emissive: intensity in every channel (premultiplied).
local function light_texel(st, x, y)
  return st.px[y * st.w + x + 1] * M.STEP / 255, 0, 0, 0
end
local function emissive_texel(st, x, y)
  local v = st.px[y * st.w + x + 1]
  return v, v, v, v
end

-- Width of the stamp atlas in texels; PAD transparent texels around every
-- stamp. A zero texel adds nothing under blend add, so even a sample that
-- strayed past a stamp's own rectangle could not change a pixel.
M.STAMP_ATLAS_W = 256
M.STAMP_PAD = 1

-- Every light stamp (lights.stamp_set: each (r, s) any source can ask for
-- under any preset and flash mode) and every emissive stamp in ONE texture
-- (G4 native findings N2). The light and emissive passes then draw every
-- stamp from the same texture, so LÖVE batches a pass into one draw call
-- however many stamp sizes it uses; with one image per stamp size, every
-- change of size broke the batch (the 102 draw calls of the busiest stage
-- 02 frames). Same texels, same positions, same blend: the same pixels.
-- post.stamps[r * 8 + s] and post.estamps[r] hold the quads; shelf packing
-- in stamp_set order.
function M.stamp_atlas(post, lg)
  if post.stamp_image then
    return post.stamp_image
  end
  local stamps, radii = lights_mod.stamp_set(lighting)
  local list = {}
  for _, rs in ipairs(stamps) do
    list[#list + 1] =
      { key = rs[1] * 8 + rs[2], st = lights_mod.light_stamp(rs[1], rs[2]), texel = light_texel }
  end
  for _, r in ipairs(radii) do
    list[#list + 1] = { r = r, st = lights_mod.emissive_stamp(r), texel = emissive_texel }
  end
  local W, P = M.STAMP_ATLAS_W, M.STAMP_PAD
  local x, y, shelf = P, P, 0
  for _, e in ipairs(list) do
    assert(e.st.w + 2 * P <= W, "post: stamp wider than the stamp atlas")
    if x + e.st.w + P > W then
      x, y, shelf = P, y + shelf + P, 0
    end
    e.x, e.y = x, y
    x = x + e.st.w + P
    shelf = math.max(shelf, e.st.h)
  end
  local H = y + shelf + P
  local data = love.image.newImageData(W, H, "rgba8")
  for _, e in ipairs(list) do
    local st = e.st
    for ty = 0, st.h - 1 do
      for tx = 0, st.w - 1 do
        data:setPixel(e.x + tx, e.y + ty, e.texel(st, tx, ty))
      end
    end
  end
  local img = lg.newImage(data, { dpiscale = 1 })
  img:setFilter("nearest", "nearest")
  img:setWrap("clamp", "clamp")
  for _, e in ipairs(list) do
    local q = lg.newQuad(e.x, e.y, e.st.w, e.st.h, W, H)
    if e.key then
      post.stamps[e.key] = q
    else
      post.estamps[e.r] = q
    end
  end
  post.stamp_image, post.stamp_data = img, data
  return img
end

-- A stamp outside lights.stamp_set (never in play: stamp_set enumerates
-- every source, preset and flash mode) gets its own image, as every stamp
-- did before the atlas, so drawing never fails; it costs a draw call and
-- its texture memory, which the C7 checks would then show.
local function extra_stamp(post, lg, key, st, texel)
  local e = post.extra_stamps[key]
  if not e then
    local data = love.image.newImageData(st.w, st.h, "rgba8")
    data:mapPixel(function(x, y)
      return texel(st, x, y)
    end)
    local img = lg.newImage(data, { dpiscale = 1 })
    img:setFilter("nearest", "nearest")
    e = { img, lg.newQuad(0, 0, st.w, st.h, st.w, st.h) }
    post.extra_stamps[key] = e
  end
  return e[1], e[2]
end

-- The image and quad of light stamp (r, s) and of emissive stamp r: the
-- stamp atlas and its quad.
function M.light_quad(post, lg, r, s)
  local img = M.stamp_atlas(post, lg)
  local q = post.stamps[r * 8 + s]
  if q then
    return img, q
  end
  return extra_stamp(post, lg, "l" .. (r * 8 + s), lights_mod.light_stamp(r, s), light_texel)
end

function M.emissive_quad(post, lg, r)
  local img = M.stamp_atlas(post, lg)
  local q = post.estamps[r]
  if q then
    return img, q
  end
  return extra_stamp(post, lg, "e" .. r, lights_mod.emissive_stamp(r), emissive_texel)
end

-- The shade mask of a drop-shadow sprite: the union of its two checker
-- frames from the fx atlas, R = 1 where shadowed (drawn tinted to k/255).
function M.shadow_mask(post, lg, fxdata, meta, name, dir)
  local key = name .. "/" .. dir
  local img = post.shadow_masks[key]
  if img then
    return img
  end
  local s = meta.sprites[name]
  local frames = s.rects[dir].up
  local data = love.image.newImageData(s.w, s.h, "rgba8")
  data:mapPixel(function(x, y)
    for _, r in ipairs(frames) do
      local _, _, _, a = fxdata:getPixel(r[1] + x, r[2] + y)
      if a > 0 then
        return 1, 0, 0, 1
      end
    end
    return 0, 0, 0, 0
  end)
  img = lg.newImage(data, { dpiscale = 1 })
  img:setFilter("nearest", "nearest")
  post.shadow_masks[key] = img
  return img
end

-- Silhouette copies of the units, fx and items atlases (same size and layout, so
-- the same quads apply): R, A = 1 where a texel is opaque, else 0. Built
-- once per post stack; used to erase the shade mask under the sprites.
local silhouette_data = {} -- atlas image path .. kind -> ImageData (built once)

-- Texel values per silhouette kind: { opaque, transparent } RGBA.
local N = M.NEUTRAL / 255
local KINDS = {
  -- R = 1 where opaque: erases the shade mask (blend subtract)
  units = { { 1, 0, 0, 1 }, { 0, 0, 0, 0 } },
  fx = { { 1, 0, 0, 1 }, { 0, 0, 0, 0 } },
  items = { { 1, 0, 0, 1 }, { 0, 0, 0, 0 } }, -- G5: shield rings, the power-up
  -- neutral light where opaque, no-ops elsewhere: blend darken then
  -- lighten sets the light level under an effect to neutral
  fx_dark = { { N, N, N, 1 }, { 1, 1, 1, 1 } },
  fx_bright = { { N, 0, 0, 1 }, { 0, 0, 0, 0 } },
}

function M.silhouettes(post, lg)
  if post.silhouette then
    return post.silhouette
  end
  local atlas = require("src.render.atlas")
  local out = {}
  for key, path in pairs({
    units = atlas.UNITS,
    fx = atlas.FX,
    items = atlas.ITEMS,
    fx_dark = atlas.FX,
    fx_bright = atlas.FX,
  }) do
    local image_path = atlas.get(path).meta.image
    local data = silhouette_data[image_path .. key]
    if not data then
      local src = love.image.newImageData(image_path)
      local v = KINDS[key]
      data = love.image.newImageData(src:getWidth(), src:getHeight(), "rgba8")
      data:mapPixel(function(x, y)
        local _, _, _, a = src:getPixel(x, y)
        local c = v[a > 0 and 1 or 2]
        return c[1], c[2], c[3], c[4]
      end)
      silhouette_data[image_path .. key] = data
    end
    local img = lg.newImage(data, { dpiscale = 1 })
    img:setFilter("nearest", "nearest")
    out[key] = img
  end
  post.silhouette = out
  return out
end

-- The forest cells as one static mesh in field pixels (one rectangle per
-- horizontal run of forest cells). Forest never changes during an arena
-- load (it blocks nothing, so nothing destroys it); the mesh is rebuilt
-- when the presentation state changes.
function M.forest_mesh(lg, cells, forest_code, n, cell)
  local verts = {}
  for r = 0, n - 1 do
    local c = 0
    while c < n do
      if cells[r * n + c + 1] == forest_code then
        local c0 = c
        while c < n and cells[r * n + c + 1] == forest_code do
          c = c + 1
        end
        local x0, x1, y0, y1 = c0 * cell, c * cell, r * cell, (r + 1) * cell
        for _, v in ipairs({
          { x0, y0 },
          { x1, y0 },
          { x1, y1 },
          { x0, y0 },
          { x1, y1 },
          { x0, y1 },
        }) do
          verts[#verts + 1] = { v[1], v[2], 0, 0, 1, 1, 1, 1 }
        end
      else
        c = c + 1
      end
    end
  end
  if #verts == 0 then
    return nil
  end
  return lg.newMesh(verts, "triangles", "static")
end

local function push(list, name)
  list[#list + 1] = name
end

-- Renders one frame into `f.screen_canvas`. `f`:
--   world          the unlit world canvas (640 x 360)
--   screen_canvas  screen.canvas
--   settings       { lights, bloom, preset }
--   flash          "full" | "reduced" | "off"
--   ls             the collected lights (src/render/lights.lua)
--   draw_shadows   function(lg): draws the shade masks (shade canvas bound)
--   erase          function(lg): redraws everything above the shadows with
--                  silhouette images (blend subtract set by the caller)
--   unlit          function(lg, kind): draws the light-emitting effects with
--                  the silhouette kind "fx_dark" / "fx_bright" (light canvas,
--                  scaled 0.5; blend set by the caller)
--   forest         the forest mesh (field pixels) or nil
function M.render(post, lg, f)
  ensure(post, lg)
  local executed, fallbacks = {}, {}
  local s = f.settings
  local x, y = f.offset_x or 0, f.offset_y or 0
  local preset = lighting.presets[s.preset] or lighting.presets[lighting.default]
  local fx0, fy0, fs = pres.FIELD_X, pres.FIELD_Y, pres.FIELD_PX
  local lit = M.lights_active(post, s)
  if s.lights and not lit then
    push(fallbacks, "composite")
  end

  local bloom = M.bloom_active(post, s)
  if s.bloom and not bloom then
    push(fallbacks, "bloom")
  end
  if bloom then
    local ls = f.ls
    lg.setCanvas(post.emissive)
    lg.clear(0, 0, 0, 0)
    lg.setBlendMode("add", "premultiplied")
    for i = 1, ls.ne do
      local e = ls.emissive[i]
      lg.setColor(e.cr * e.a, e.cg * e.a, e.cb * e.a, e.a)
      local img, q = M.emissive_quad(post, lg, e.r)
      lg.draw(img, q, e.x - e.r, e.y - e.r)
    end
    lg.setColor(1, 1, 1, 1)
    lg.setBlendMode("replace", "premultiplied")

    local blur = post.shaders.bloom_blur
    blur:send("u_texel", { 1 / M.EMIT_W, 1 / M.EMIT_H })
    lg.setShader(blur)
    blur:send("u_dir", { 1, 0 })
    lg.setCanvas(post.bloom_a)
    lg.clear(0, 0, 0, 0)
    lg.draw(post.emissive, 0, 0)
    push(executed, "bloom_blur")
    blur:send("u_dir", { 0, 1 })
    lg.setCanvas(post.emissive)
    lg.clear(0, 0, 0, 0)
    lg.draw(post.bloom_a, 0, 0)
    push(executed, "bloom_blur")

    local down = post.shaders.bloom_down
    down:send("u_texel", { 1 / M.EMIT_W, 1 / M.EMIT_H })
    lg.setShader(down)
    lg.setCanvas(post.bloom_b)
    lg.clear(0, 0, 0, 0)
    lg.draw(post.emissive, 0, 0, 0, 0.5, 0.5)
    lg.setShader()
    push(executed, "bloom_down")
  end

  if lit then
    -- shade: drop shadows (k ramp steps), never on a forest cell (C3)
    lg.setCanvas(post.shade)
    lg.clear(0, 0, 0, 0)
    lg.setBlendMode("lighten", "premultiplied")
    lg.setColor(preset.shadow / 255, 0, 0, 1)
    f.draw_shadows(lg)
    if f.erase then
      -- nothing drawn above the shadows is shaded (as with post off, where
      -- the checkerboard shadows lie under tanks, shells and effects)
      lg.setBlendMode("subtract", "premultiplied")
      lg.setColor(1, 1, 1, 1)
      f.erase(lg)
    end
    if f.forest then
      lg.setBlendMode("replace", "premultiplied")
      lg.setColor(0, 0, 0, 0)
      lg.draw(f.forest, fx0, fy0)
    end

    -- light: neutral outside the battlefield, ambient inside, then stamps
    lg.setCanvas({ post.light, stencil = true })
    lg.clear(M.NEUTRAL / 255, 0, 0, 1)
    lg.setBlendMode("replace", "premultiplied")
    local ambient = preset.ambient
    if f.lighting then
      ambient = math.max(-1, math.min(0, ambient + f.lighting.ambient))
    end
    lg.setColor((M.NEUTRAL + M.STEP * ambient) / 255, 0, 0, 1)
    local lx, ly, lw = fx0 / 2, fy0 / 2, fs / 2
    lg.rectangle("fill", lx, ly, lw, lw)
    lg.setBlendMode("add", "premultiplied")
    lg.setColor(1, 1, 1, 1)
    lg.setScissor(lx, ly, lw, lw)
    local ls = f.ls
    local masked = 0
    for i = 1, ls.n do
      local l = ls.lights[i]
      if l.masked then
        masked = masked + 1
      else
        local img, q = M.light_quad(post, lg, l.r, l.s)
        lg.draw(img, q, l.x - l.r, l.y - l.r)
      end
    end
    if masked > 0 then
      if f.forest then
        lg.stencil(function()
          lg.draw(f.forest, lx, ly, 0, 0.5, 0.5)
        end, "replace", 1)
        lg.setStencilTest("equal", 0)
      end
      for i = 1, ls.n do
        local l = ls.lights[i]
        if l.masked then
          local img, q = M.light_quad(post, lg, l.r, l.s)
          lg.draw(img, q, l.x - l.r, l.y - l.r)
        end
      end
      lg.setStencilTest()
    end
    if f.unlit then
      -- effects are light sources, never lit themselves: the light level
      -- under every light-emitting effect is set back to neutral (darken,
      -- then lighten)
      lg.setColor(1, 1, 1, 1)
      lg.push()
      lg.scale(0.5, 0.5)
      lg.setBlendMode("darken", "premultiplied")
      f.unlit(lg, "fx_dark")
      lg.setBlendMode("lighten", "premultiplied")
      f.unlit(lg, "fx_bright")
      lg.pop()
    end
    lg.setScissor()

    -- composite: world -> screen.canvas, the only place light is applied
    lg.setCanvas(f.screen_canvas)
    lg.setBlendMode("replace", "premultiplied")
    lg.setColor(1, 1, 1, 1)
    local sh = post.shaders.composite
    sh:send("u_lut", post.lut)
    sh:send("u_light", post.light)
    sh:send("u_shade", post.shade)
    lg.setShader(sh)
    lg.draw(f.world, x, y)
    lg.setShader()
    push(executed, "composite")
  else
    lg.setCanvas(f.screen_canvas)
    lg.setBlendMode("replace", "premultiplied")
    lg.setColor(1, 1, 1, 1)
    lg.draw(f.world, x, y)
    push(executed, "blit")
  end

  if bloom then
    local add = post.shaders.bloom_add
    local cap = preset.bloom.cap
    if f.flash ~= "full" then
      cap = cap / 2 -- C5: reduced (and off) halve the bloom cap
    end
    add:send("u_eighth", post.bloom_b)
    add:send("u_qtexel", { 1 / M.EMIT_W, 1 / M.EMIT_H })
    add:send("u_etexel", { 1 / M.EIGHTH_W, 1 / M.EIGHTH_H })
    add:send("u_weights", lighting.bloom_weights)
    add:send("u_intensity", preset.bloom.intensity)
    add:send("u_cap", cap)
    lg.setShader(add)
    lg.setCanvas(f.screen_canvas)
    lg.setBlendMode("add", "premultiplied")
    lg.setScissor(fx0 + x, fy0 + y, fs, fs)
    lg.draw(post.emissive, x, y, 0, 4, 4)
    lg.setScissor()
    lg.setShader()
    push(executed, "bloom_add")
    post.bloom_cap = cap
  end

  lg.setShader()
  lg.setBlendMode("alpha", "alphamultiply")
  lg.setColor(1, 1, 1, 1)
  post.executed = executed
  post.fallbacks = fallbacks
  post.frames = post.frames + 1
end

-- The shader-off path alone (tests and the `--post=off` reference).
function M.present(post, lg, world, x, y)
  lg.setBlendMode("replace", "premultiplied")
  lg.setColor(1, 1, 1, 1)
  lg.draw(world, x or 0, y or 0)
  lg.setBlendMode("alpha", "alphamultiply")
  post.executed = { "blit" }
  post.fallbacks = {}
  post.frames = post.frames + 1
end

return M
