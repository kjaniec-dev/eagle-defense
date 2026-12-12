-- luacheck: std luajit+love, globals love, ignore 631
-- G6 sandbox review sheet (G6_PLAN §9, no separate art rounds): the stun cue
-- in the three flash modes, the HUD effect row while stunned, and the
-- controller notice in the status strip, as full 640 x 360 frames of the REAL
-- presentation (tools/art_review_sheet/scenes.lua). From the repo root:
--
--   xvfb-run -a love tools/g6_review_sheet [OUT_DIR]   (default docs/evidence/G6/review)
--
-- Writes one PNG per scene and README.md (what each shows, what to judge, the
-- SHA-256 of every file). SANDBOX evidence only (Linux, Xvfb, software GL),
-- never native. Exit status 0 = OK, 1 = failure.

local ROOT = love.filesystem.getWorkingDirectory()
package.path = ROOT .. "/?.lua;" .. ROOT .. "/?/init.lua;" .. package.path

love.errorhandler = function(msg)
  print("G6 SHEET FAIL " .. debug.traceback(tostring(msg), 2))
  return function()
    return 1
  end
end

love.graphics.setDefaultFilter("nearest", "nearest")
require("tools.art_review_sheet.rootfs").install(ROOT)

local S = require("tools.art_review_sheet.scenes")

local function write(path, bytes)
  local f = assert(io.open(path, "wb"))
  f:write(bytes)
  f:close()
end

local function hex(bytes)
  return love.data.encode("string", "hex", love.data.hash("sha256", bytes))
end

-- Two players side by side on open ground; P2 is stunned (and a forest tile
-- covers a second, stunned P2 in the `forest` scene).
local function scene(flash, opts)
  opts = opts or {}
  local st = S.state({ rules = 3, players = 2, flash = flash, debug_hud = opts.strip })
  local w = st.world
  S.clear(w)
  S.only(w, { S.player(w, 1), S.player(w, 2) })
  S.place(S.player(w, 1), 120, 150)
  S.place(S.player(w, 2), 190, 150)
  S.player(w, 2).stun = opts.stun or w.tuning.stun_ticks
  S.player(w, 2).shield = 0
  S.player(w, 1).shield = 0
  if opts.forest then
    S.fill(w, 180, 140, 230, 190, S.CODE.forest)
  end
  if opts.notice then
    local notes = type(opts.notice) == "table" and opts.notice or { opts.notice }
    st.pad_status = { text = table.concat(notes, "  "), notes = notes, ttl = 240 }
  end
  return st
end

local SCENES = {
  {
    "stun-full",
    "The stun cue, flash mode full: P2 (right) wears the steady ice tint; its HUD panel reads STUNNED (not READY) and the effect row reads STUN with its draining bar.",
    function()
      return scene("full")
    end,
  },
  {
    "stun-reduced",
    "Flash mode reduced: identical (the cue is steady in every mode).",
    function()
      return scene("reduced")
    end,
  },
  {
    "stun-off",
    "Flash mode off: identical (essential feedback, never removed).",
    function()
      return scene("off")
    end,
  },
  {
    "stun-half",
    "Half way through the stun: the HUD bar is half drained.",
    function()
      return scene("full", { stun = 90 })
    end,
  },
  {
    "stun-forest",
    "Stunned P2 under a forest canopy: the tank is hidden as always, only the HUD (STUNNED status, STUN row) shows the stun.",
    function()
      return scene("full", { forest = true })
    end,
  },
  {
    "notice-lost",
    "Controller notice in the status strip (F9 strip): P1 PAD LOST.",
    function()
      return scene("full", { strip = true, stun = 0, notice = "P1 PAD LOST" })
    end,
  },
  {
    "notice-burst",
    "Six notices arriving in one tick: the strip shows a bounded, prioritised line (lost, join, ready first) and counts the rest with +N; it never runs past the 312 px strip.",
    function()
      return scene("full", {
        strip = true,
        stun = 0,
        notice = {
          "PAD 2 SPARE: PRESS FIRE TO JOIN",
          "PAD NEUTRAL FIRST",
          "UNSUPPORTED PAD",
          "P2 PAD LOST",
          "P1 PAD JOINED",
          "P1 PAD READY",
        },
      })
    end,
  },
  {
    "notice-join",
    "Controller notice: a spare pad waiting to claim a vacant slot.",
    function()
      return scene("full", { strip = true, stun = 0, notice = "PAD 1 SPARE: PRESS FIRE TO JOIN" })
    end,
  },
}

function love.load(args)
  local out = args[1] or (ROOT .. "/docs/evidence/G6/review")
  os.execute('mkdir -p "' .. out .. '"')
  local lines = {
    "# G6 sandbox review sheet",
    "",
    "Frames of the real presentation (`tools/g6_review_sheet`, 640 x 360, 1 texel per pixel). **SANDBOX EVIDENCE: Linux, Xvfb, software GL. Not native.** The stun cue, the HUD row and the controller notices are judged here at a glance; native feel and readability are the owner session's (`docs/acceptance/G6-macos.md`).",
    "",
    "| File | What it shows | SHA-256 |",
    "|---|---|---|",
  }
  for _, sc in ipairs(SCENES) do
    local img = S.capture(sc[3]())
    local png = img:encode("png"):getString()
    local name = sc[1] .. ".png"
    write(out .. "/" .. name, png)
    lines[#lines + 1] = ("| `%s` | %s | `%s` |"):format(name, sc[2], hex(png))
    print(("G6 PANEL %s sha256=%s"):format(name, hex(png)))
    S.release()
  end
  write(out .. "/README.md", table.concat(lines, "\n") .. "\n")
  print(("G6 SHEET OK panels=%d out=%s"):format(#SCENES, out))
  os.exit(0)
end
