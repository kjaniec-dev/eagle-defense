-- Review-capture verifier (tools/review_captures.sh): headless LÖVE tool,
-- CPU only. It only decodes PNG files into ImageData; no window, no
-- graphics module, no Xvfb needed.
function love.conf(t)
  t.identity = "eagle-defense-review-verify"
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
