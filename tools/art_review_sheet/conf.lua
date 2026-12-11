-- luacheck: std luajit+love, globals love
-- G5 art review tool (WP6b, §8.7): a LÖVE project that renders the real
-- presentation into canvases (so it needs a window and the graphics module:
-- run it under Xvfb, `xvfb-run -a love tools/art_review_sheet [OUT_DIR]`).
-- No audio, input or physics.
function love.conf(t)
  t.identity = "eagle-defense-art-review-sheet"
  t.version = "11.5"
  t.console = false
  t.window.title = "Eagle Defense art review sheet"
  t.window.width = 640
  t.window.height = 360
  t.window.resizable = false
  t.window.highdpi = false
  t.window.vsync = 0
  t.modules.audio = false
  t.modules.sound = false
  t.modules.joystick = false
  t.modules.keyboard = false
  t.modules.mouse = false
  t.modules.touch = false
  t.modules.physics = false
  t.modules.video = false
  t.modules.event = true
  t.modules.timer = false
  t.modules.system = false
end
