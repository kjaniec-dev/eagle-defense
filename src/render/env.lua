-- Terrain atlas residency for an arena session. Terrain views own their
-- canvases and batches. The app drops those before letting this owner
-- release an atlas. The post stack keeps the single shared LUT.
local atlas = require("src.render.atlas")
local lighting = require("config.lighting")
local profiles = require("config.presentation").ENVIRONMENTS

local M = {}

function M.profile(name)
  local profile = profiles[name]
  if not profile then
    return profiles.classic, lighting.environments.classic
  end
  assert(
    not profile.lut or profile.lut == profiles.classic.lut,
    "environment requires the shared LUT"
  )
  return profile, lighting.environments[name] or lighting.environments.classic
end

function M.new()
  return {}
end

function M.prepare(owner, profile)
  local path = profile.terrain
  if path ~= owner.active and path ~= owner.prepared then
    assert(not owner.prepared, "release the abandoned environment before preparing another")
    atlas.get(path)
    owner.prepared = path
  end
end

function M.discard(owner)
  if owner.prepared then
    atlas.release(owner.prepared)
    owner.prepared = nil
  end
end

function M.activate(owner, profile)
  local path = profile.terrain
  if path ~= owner.active then
    assert(path == owner.prepared, "activate requires a prepared environment")
    local previous = owner.active
    owner.active, owner.prepared = path, nil
    if previous then
      atlas.release(previous)
    end
  end
end

function M.release(owner)
  M.discard(owner)
  if owner.active then
    atlas.release(owner.active)
    owner.active = nil
  end
end

return M
