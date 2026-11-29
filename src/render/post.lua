-- The post stack (G3_PLAN §10, clarifications C2 and C5), shader-off path.
-- R2 completes the shader-off architecture: the unlit world canvas reaches
-- the final internal canvas (screen.canvas) through exactly one plain blit
-- with blend mode `replace`, so the frame the smoke checks is the
-- palette-pure world, unchanged. The light, bloom, composite and CRT passes
-- (GLSL, R3) plug in here later; until then `executed` names only "blit".
-- Every frame records the passes it executed (C5: a shader-on run must
-- prove each requested pass ran; the shader-off frame is the reference for
-- the pixel-perfect and cell-accurate checks).

local M = {}

function M.new()
  return { executed = {}, frames = 0 }
end

-- Blits `world` into the current canvas (the caller has set screen.canvas).
function M.present(post, lg, world)
  lg.setBlendMode("replace", "premultiplied")
  lg.setColor(1, 1, 1, 1)
  lg.draw(world, 0, 0)
  lg.setBlendMode("alpha", "alphamultiply")
  post.executed = { "blit" }
  post.frames = post.frames + 1
end

return M
