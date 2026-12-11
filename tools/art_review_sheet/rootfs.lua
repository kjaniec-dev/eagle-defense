-- luacheck: std luajit+love, globals love
-- Repo-root file access for the review tool. The tool is run as
-- `love tools/art_review_sheet`, so LÖVE's virtual filesystem is rooted in
-- the tool's own directory, but the real presentation modules read the atlas
-- metadata, the atlas images, the palette, the shaders and the levels
-- through `love.filesystem.read`, `love.image.newImageData(path)` and
-- `love.graphics.newImage(path)`. `install(root)` makes those three calls
-- fall back to the repo (read through io, wrapped in FileData): the bytes
-- are exactly the files `love .` would read. Nothing else is changed.

local M = {}

local function read(root, path)
  local f = io.open(root .. "/" .. path, "rb")
  if not f then
    return nil
  end
  local s = f:read("*a")
  f:close()
  return s
end

function M.install(root)
  local fs, image, graphics = love.filesystem, love.image, love.graphics
  local fs_read = fs.read
  local new_data = image.newImageData
  local new_image = graphics.newImage

  local function file_data(path)
    local bytes = assert(read(root, path), "rootfs: cannot read " .. path)
    return fs.newFileData(bytes, path)
  end

  fs.read = function(path, ...)
    if type(path) == "string" then
      local bytes = read(root, path)
      if bytes then
        return bytes, #bytes
      end
    end
    return fs_read(path, ...)
  end
  image.newImageData = function(a, ...)
    if type(a) == "string" and select("#", ...) == 0 then
      return new_data(file_data(a))
    end
    return new_data(a, ...)
  end
  graphics.newImage = function(a, ...)
    if type(a) == "string" then
      return new_image(new_data(file_data(a)), ...)
    end
    return new_image(a, ...)
  end
  M.read = function(path)
    return read(root, path)
  end
end

return M
