function love.load(_, raw)
  local function run()
    local major, minor = love.getVersion()
    assert(major == 11 and minor == 5, "LÖVE 11.5 required")
    local mode, out, root = assert(raw[2]), assert(raw[3]), assert(raw[4])
    package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path
    if mode == "preflight" then
      require("preflight")(out)
      return
    end
    require("decode")(out, mode == "production")
    if mode == "production" then
      require("runtime")()
    end
  end
  local ok, err = xpcall(run, debug.traceback)
  if not ok then
    io.stderr:write(err, "\n")
  end
  love.event.quit(ok and 0 or 1)
end
