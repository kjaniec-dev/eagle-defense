-- luacheck: std luajit+love, globals love
-- Run from the repository root. See docs/evidence/G7.md for commands.
local root = love.filesystem.getWorkingDirectory()
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. package.path
require("tools.art_review_sheet.rootfs").install(root)

local lg = love.graphics
local App
local config = require("config.presentation")
local fixture = require("tests.fixtures.environment_atlases")

love.errorhandler = function(msg)
  print("G7 TOOL FAIL " .. debug.traceback(tostring(msg), 2))
  return function()
    return 1
  end
end

local function write(path, bytes)
  local file = assert(io.open(path, "wb"))
  assert(file:write(bytes))
  assert(file:close())
end

local function sha256(bytes)
  return love.data.encode("string", "hex", love.data.hash("sha256", bytes))
end

local function frame(st, screen)
  screen = screen or App.screen
  screen:begin()
  st:draw()
  screen:finish()
end

local function state(argv)
  App.load(argv)
  App.machine:flush()
  return App.machine.current
end

local function sheet(out, use_fixtures)
  if use_fixtures then
    fixture.install(love)
  end
  local names = {}
  for _, name in ipairs(fixture.NAMES) do
    if config.ENVIRONMENTS[name] then
      names[#names + 1] = name
    end
  end
  local w, h = config.CANVAS_W, config.CANVAS_H
  local header, row = 28, h + 26
  local sheet_canvas = lg.newCanvas(3 * w, header + #names * row, { dpiscale = 1 })
  sheet_canvas:setFilter("nearest", "nearest")
  local screen = require("src.render.screen").new()
  local ctx = {
    stage = 2,
    players = 2,
    rules = 3,
    environments = require("src.render.env").new(),
    read_stage = function(id)
      return love.filesystem.read(("levels/%02d.lua"):format(id))
    end,
  }
  local st = require("src.app.states.arena").new(ctx)
  st:enter()
  local args = require("src.app.args")
  lg.setCanvas(sheet_canvas)
  lg.clear(0.06, 0.07, 0.09, 1)
  lg.setColor(1, 1, 1, 1)
  local _, _, vendor, renderer = lg.getRendererInfo()
  local caption = use_fixtures and "TEST-ONLY ENVIRONMENT FIXTURES" or "ENVIRONMENT REVIEW"
  lg.print(
    caption .. "  |  SANDBOX  |  Stage 02 Frost Line  |  " .. vendor .. " " .. renderer,
    10,
    7
  )
  lg.setCanvas()
  local tiles = {}
  for i, name in ipairs(names) do
    -- Use the app's normal stage restart seam for each environment.
    ctx.env = name
    st:start()
    for tick = 1, 120 do
      st:tick(args.stage_smoke_frame(tick))
    end
    for col, mode in ipairs({ "post off", "balanced", "cinematic" }) do
      st.post.lights, st.post.bloom = col > 1, col > 1
      st.post.preset = col == 3 and "cinematic" or "balanced"
      frame(st, screen)
      local x, y = (col - 1) * w, header + (i - 1) * row
      lg.setCanvas(sheet_canvas)
      lg.setColor(1, 1, 1, 1)
      local label = name:upper() .. "  /  " .. mode
      if use_fixtures and name ~= "classic" then
        label = label .. "  /  TEST-ONLY"
      end
      lg.print(label, x + 10, y + 6)
      lg.draw(screen.canvas, x, y + 26)
      lg.setCanvas()
      if col == 1 then
        local pixels = screen.canvas:newImageData()
        local hash = sha256(pixels:getString())
        assert(not tiles[hash], "repeated environment image for " .. name)
        tiles[hash] = true
        pixels:release()
      end
    end
  end
  local hashes =
    { "# " .. caption .. " (sandbox)", "", "Same layout and scripted inputs in each row.", "" }
  local scaled =
    lg.newCanvas(sheet_canvas:getWidth() * 3, sheet_canvas:getHeight() * 3, { dpiscale = 1 })
  lg.setCanvas(scaled)
  lg.setColor(1, 1, 1, 1)
  lg.draw(sheet_canvas, 0, 0, 0, 3, 3)
  lg.setCanvas()
  for i, target in ipairs({ sheet_canvas, scaled }) do
    local filename = "stage02-" .. (i == 1 and "1x" or "3x") .. ".png"
    local pixels = target:newImageData()
    local encoded = pixels:encode("png"):getString()
    pixels:release()
    write(out .. "/" .. filename, encoded)
    hashes[#hashes + 1] = "- `" .. sha256(encoded) .. "`  " .. filename
  end
  write(out .. "/README.md", table.concat(hashes, "\n") .. "\n")
  print("G7 SHEET OK " .. #names .. " environments")
end

local function production(out)
  local hashes = {}
  local groups = {
    { suffix = "representative", sheet = "representatives", title = "REPRESENTATIVE BATTLEFIELDS" },
    { suffix = "details", sheet = "terrain-details", title = "TERRAIN AND FIXTURES" },
    { suffix = "projectiles", sheet = "projectile-readability", title = "PROJECTILE READABILITY" },
    { suffix = "readability", sheet = "units-and-pickups", title = "UNITS AND PICKUPS" },
    { suffix = "flash", sheet = "accessibility", title = "FLASH MODES" },
  }
  local function save(name, bytes)
    write(out .. "/" .. name, bytes)
    hashes[#hashes + 1] = sha256(bytes) .. "  " .. name
  end
  local function png(c)
    local pixels = c:newImageData()
    local bytes = pixels:encode("png"):getString()
    pixels:release()
    return bytes
  end
  local function export(name, canvas)
    save(name .. "-1x.png", png(canvas))
    local scaled = lg.newCanvas(canvas:getWidth() * 3, canvas:getHeight() * 3, { dpiscale = 1 })
    lg.setCanvas(scaled)
    lg.setColor(1, 1, 1, 1)
    lg.draw(canvas, 0, 0, 0, 3, 3)
    lg.setCanvas()
    save(name .. "-3x.png", png(scaled))
    scaled:release()
  end
  require("tools.g7_review_sheet.production").run(function(name, canvas)
    export(name, canvas)
    for _, group in ipairs(groups) do
      if name:match("-" .. group.suffix .. "$") then
        group[#group + 1] = canvas
        return
      end
    end
    canvas:release()
  end, function(name, frames)
    save(name .. "-animation.png", require("tools.lib.apng").assemble(frames, 1, 10))
  end)
  for _, group in ipairs(groups) do
    local w, h = group[1]:getDimensions()
    local cols, gap, header = 2, 8, 24
    local rows = math.ceil(#group / cols)
    local contact =
      lg.newCanvas(cols * (w + gap) + gap, header + rows * (h + gap), { dpiscale = 1 })
    lg.setCanvas(contact)
    lg.clear(0.06, 0.07, 0.09, 1)
    lg.setColor(1, 1, 1, 1)
    lg.print(group.title .. "  |  SANDBOX (llvmpipe)  |  TEST-ONLY BATTLEFIELDS", gap, 5)
    for i, canvas in ipairs(group) do
      lg.draw(
        canvas,
        gap + (i - 1) % cols * (w + gap),
        header + math.floor((i - 1) / cols) * (h + gap)
      )
    end
    lg.setCanvas()
    export(group.sheet, contact)
    contact:release()
    for _, canvas in ipairs(group) do
      canvas:release()
    end
  end
  write(out .. "/production.sha256", table.concat(hashes, "\n") .. "\n")
end

-- Change only the test stage's presentation label. The production atlas
-- still comes from the actual registered profile and the shipped PNG.
local function stage02_environment(name)
  assert(name ~= "classic" and config.ENVIRONMENTS[name], "expected a production environment")
  local read = love.filesystem.read
  local serialize = require("src.core.serialize")
  love.filesystem.read = function(path, ...)
    if path == "levels/02.lua" then
      local stage = assert(serialize.decode((read(path))))
      stage.env = name
      local bytes = serialize.encode(stage)
      return bytes, #bytes
    end
    return read(path, ...)
  end
end

local function residency(name)
  if name then
    stage02_environment(name)
  else
    fixture.install(love, "countryside")
  end
  name = name or "countryside"
  local bot = require("src.app.stage_bot")
  local arena = require("src.app.states.arena")
  local args = require("src.app.args")
  local render = require("src.render.arena_view")
  arena.SEED = require("tests.sim.campaign_helpers").CHAIN_SEED
  local st = state({ "--stage=01", "--players=2", "--rules=2", "--vsync=off" })
  local function measure()
    lg.flushBatch()
    collectgarbage("collect")
    return lg.getStats().texturememory, collectgarbage("count")
  end
  local function switch(key)
    st:keypressed(key)
    frame(st)
    return measure()
  end
  frame(st)
  local original = measure()
  assert(switch("f6") == original and st.env == name)
  local lut = render.post_state().lut
  assert(switch("shift_f6") == original and st.env == "classic")
  local _, heap_before = measure()
  for _ = 1, 6 do
    assert(switch("f6") == original)
    assert(switch("f6") == original)
  end
  local _, heap_after = measure()
  assert(render.post_state().lut == lut, "the environment switch replaced the shared LUT")
  assert(heap_after - heap_before <= 256, "switch-cycle retained Lua heap exceeded 256 KiB")
  local function warm_successor()
    local driver = bot.new()
    for _ = 1, 15000 do
      st:tick(bot.frame(driver, st.world))
      if st.phase == "tally" then
        break
      end
    end
    assert(st.phase == "tally", "fixture run did not reach the tally")
    for _ = 1, arena.TALLY_MIN_TICKS do
      st:tick(args.stage_smoke_frame(120))
    end
    for _ = 1, #arena.WARM_STEPS do
      frame(st)
    end
    return measure()
  end
  local peak = warm_successor()
  assert(peak - original == 1024 * 664 * 4 + 2 * 312 * 312 * 4, "unexpected warm texture delta")
  local abandoned = switch("f2")
  assert(abandoned == original, "abandoned successor retained texture memory")
  assert(warm_successor() == peak)
  local installed = switch("return")
  assert(installed == original and st.env == name, "installed successor retained old textures")
  print(
    (
      "G7 RESIDENCY OK environment=%s active_bytes=%d prepared_bytes=%d abandoned_bytes=%d "
      .. "installed_bytes=%d cycle_heap_delta_kib=%.2f"
    ):format(name, original, peak, abandoned, installed, heap_after - heap_before)
  )
end

local function cycle_production()
  local render = require("src.render.arena_view")
  local atlas = require("src.render.atlas")
  local args = require("src.app.args")
  local campaign = require("src.sim.campaign")
  local retained_heap = require("tools.lib.retained_heap")
  local resources = require("src.render.env").new()
  local ctx = {
    stage = 1,
    players = 2,
    rules = 3,
    environments = resources,
    read_stage = function(id)
      return love.filesystem.read(("levels/%02d.lua"):format(id))
    end,
  }
  local st = require("src.app.states.arena").new(ctx)
  st:enter()
  local screen = require("src.render.screen").new()
  frame(st, screen)
  local lut = render.post_state().lut
  local function measure()
    lg.flushBatch()
    local heap = retained_heap.measure()
    return lg.getStats().texturememory, heap
  end
  local function round_trip()
    for i = 1, #args.STAGES do
      local next_stage = args.STAGES[i % #args.STAGES + 1]
      local _, name = campaign.chapter_of(next_stage)
      local old = st.pres.terrain
      local previous_env = st.env
      st:keypressed("f6")
      st:tick(args.stage_smoke_frame(120))
      frame(st, screen)
      local live = st.pres.terrain
      local path = config.ENVIRONMENTS[name].terrain
      local image = atlas.image(path)
      assert(
        st.stage == next_stage and st.env == name,
        "F6 did not advance to the next campaign stage"
      )
      assert(resources.active == path and not resources.prepared)
      if previous_env ~= name then
        assert(old.batch == nil and old.anim == nil, "released terrain retains its batches")
      end
      assert(live.batch:getTexture() == image and live.anim:getTexture() == image)
      assert(render.post_state().lut == lut, "changed LUT during production sweep")
    end
    return measure()
  end
  local bytes, heap = round_trip()
  local again, final_heap = round_trip()
  local growth = final_heap - heap
  assert(bytes == again, ("five-environment cycle texture bytes: %d -> %d"):format(bytes, again))
  assert(growth <= 256, ("five-environment cycle retained Lua heap grew %.2f KiB"):format(growth))
  print(
    ("G7 FIVE-ENV OK switches=%d active_bytes=%d cycle_heap_delta_kib=%.2f"):format(
      #args.STAGES * 2,
      again,
      growth
    )
  )
end

-- The render-check modes run the actual application loop and F6 sweep.
function love.run()
  -- luacheck: push ignore 143
  local argv = love.arg.parseGameArguments(arg)
  -- luacheck: pop
  -- The atlas fault and residency scenarios use a two-stage catalog with an
  -- overridden stage 02. Set it before the app snapshots the order.
  if argv[1] == "--check" or argv[1] == "--production-check" or argv[1] == "--residency" then
    require("config.campaign").stages = { 1, 2 }
  end
  App = require("src.app.app")
  if argv[1] == "--check" or argv[1] == "--production-check" then
    if argv[1] == "--check" then
      fixture.install(love, "countryside")
    else
      stage02_environment(table.remove(argv, 2))
    end
    table.remove(argv, 1)
    App.load(argv)
    return function()
      App.frame(1 / 60)
      App.draw()
      return App.exit_code
    end
  end
  local ok, err = xpcall(function()
    if argv[1] == "--residency" then
      residency(argv[2])
    elseif argv[1] == "--cycle-production" then
      cycle_production()
    elseif argv[1] == "--validate-production" then
      require("tools.g7_review_sheet.production").run()
    else
      local out = assert(argv[1], "review-sheet output directory required")
      sheet(out, argv[2] == "--fixtures")
      if argv[2] ~= "--fixtures" then
        production(out)
      end
    end
  end, debug.traceback)
  if not ok then
    print(err)
  end
  return function()
    return ok and 0 or 1
  end
end
