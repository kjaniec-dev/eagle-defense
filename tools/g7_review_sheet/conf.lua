-- luacheck: std luajit+love, globals love
function love.conf(t)
  t.identity = "eagle-defense-g7-review"
  t.version = "11.5"
  t.window.width = 640
  t.window.height = 360
  t.window.vsync = 0
  t.modules.audio = false
  t.modules.physics = false
end
