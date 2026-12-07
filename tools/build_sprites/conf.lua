-- G3 asset builder (G3-D1): headless LÖVE tool, CPU only. Run from the repo
-- root: `love tools/build_sprites [--check | --sheet <dir> | --preview <dir>]`.
-- No window and no graphics module: pixels are written into ImageData, so
-- the output needs no GPU or Xvfb.
function love.conf(t)
  t.identity = "eagle-defense-build-sprites"
  t.version = "11.5"
  t.console = false
  t.window = false
  t.modules.window = false
  t.modules.graphics = false
  t.modules.audio = false
  t.modules.sound = false
  t.modules.joystick = false
  t.modules.keyboard = false
  t.modules.mouse = false
  t.modules.touch = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.event = false
  t.modules.timer = false
  t.modules.system = false
end
