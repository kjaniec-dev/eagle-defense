-- luacheck: std luajit+love, globals love
-- G5 art review sheet tool: headless LÖVE, CPU only (ImageData). Run from
-- the repo root: `love tools/art_review_sheet [out.png]`.
function love.conf(t)
  t.identity = "eagle-defense-art-review-sheet"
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
