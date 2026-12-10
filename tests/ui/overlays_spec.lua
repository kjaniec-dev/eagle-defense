-- The tally, game-over and campaign-complete overlays (src/ui/overlays.lua;
-- G5_PLAN §8.2): pure functions of plain data, drawn through the recording
-- graphics stub. Proves the content the plan lists, that everything lies
-- inside its box, the box inside the battlefield frame (so never over a HUD
-- plate) and inside 640 x 360, and that text keeps its roles.

local overlays = require("src.ui.overlays")
local hud = require("src.ui.hud")
local text = require("src.ui.text")
local atlas = require("src.render.atlas")
local gfx_stub = require("tests.render.gfx_stub")
local G = require("tests.render.g5_helpers")

local stub, restore
before_each(function()
  stub, restore = gfx_stub.install()
end)
after_each(function()
  restore()
end)

-- Records one overlay draw: texts, sprites (with their sizes) and rectangles.
local function record(fn, data)
  local lg = stub.love.graphics
  local out = { texts = {}, sprites = {}, rects = {} }
  local rectangle, draw, text_draw = lg.rectangle, lg.draw, text.draw
  lg.rectangle = function(mode, x, y, w, h)
    out.rects[#out.rects + 1] = { x, y, w, h }
    return rectangle(mode, x, y, w, h)
  end
  lg.draw = function(d, q, x, y, ...)
    if d.type == "Image" and type(q) == "table" and q.type == "Quad" then
      local s = stub.sprite_of(q, d)
      out.sprites[#out.sprites + 1] =
        { name = s.name, variant = s.variant, x = x, y = y, w = q.w, h = q.h }
    end
    return draw(d, q, x, y, ...)
  end
  text.draw = function(g, s, x, y, face, color, opts)
    out.texts[#out.texts + 1] = {
      s = s,
      x = x,
      y = y,
      w = text.width(s, face),
      h = text.FACES[face].h,
      face = face,
      color = color,
      role = opts and opts.role,
    }
    return text_draw(g, s, x, y, face, color, opts)
  end
  local ok, err = pcall(fn, lg, data)
  lg.rectangle, lg.draw, text.draw = rectangle, draw, text_draw
  assert(ok, err)
  return out
end

local function find(texts, s)
  for _, t in ipairs(texts) do
    if t.s == s then
      return t
    end
  end
end

local function tally_data(players)
  local rows = {}
  for slot = 1, players do
    rows[slot] = {
      kills = { 12 - slot, 3, 2, 1 },
      points = { (12 - slot) * 100, 600, 600, 400 },
      pickups = 2,
      pickup_points = 1000,
      stage_score = 4800 + slot,
      total_score = 19800 + slot,
    }
  end
  return { kind = "tally", stage = 2, players = players, rows = rows, grenade = 3, ready = true }
end

local function over_data(reason, players)
  local scores = {}
  for slot = 1, players do
    scores[slot] = 1000 * slot
  end
  return { kind = "game_over", reason = reason, stage = 2, players = players, scores = scores }
end

local function complete_data(players)
  local scores, kills = {}, {}
  for slot = 1, players do
    scores[slot] = 52000 + slot
    kills[slot] = { 40, 20, 11, 7 }
  end
  return { kind = "campaign_complete", players = players, scores = scores, kills = kills }
end

local CASES = {
  { "tally 1P", "tally", tally_data(1) },
  { "tally 2P", "tally", tally_data(2) },
  { "game over (hq) 1P", "game_over", over_data("hq_destroyed", 1) },
  { "game over (players out) 2P", "game_over", over_data("players_out", 2) },
  { "campaign complete 1P", "campaign_complete", complete_data(1) },
  { "campaign complete 2P", "campaign_complete", complete_data(2) },
}

describe("overlays: layout", function()
  for _, case in ipairs(CASES) do
    it(case[1] .. ": everything inside its box, the box inside the battlefield", function()
      local box = overlays.BOX[case[2]]
      local f = overlays.FIELD
      assert.is_true(box[1] >= f[1] and box[2] >= f[2])
      assert.is_true(box[1] + box[3] <= f[1] + f[3] and box[2] + box[4] <= f[2] + f[4])
      assert.is_true(
        box[1] >= 0 and box[2] >= 0 and box[1] + box[3] <= 640 and box[2] + box[4] <= 360
      )
      local out = record(overlays.draw, case[3])
      assert.is_true(#out.texts > 3)
      for _, t in ipairs(out.texts) do
        assert.is_true(t.role == "label" or t.role == "value", t.s)
        assert.is_true(t.x >= box[1] + 3 and t.x + t.w <= box[1] + box[3] - 3, ("%q x"):format(t.s))
        assert.is_true(t.y >= box[2] + 3 and t.y + t.h <= box[2] + box[4] - 3, ("%q y"):format(t.s))
      end
      for _, s in ipairs(out.sprites) do
        assert.is_true(s.x >= box[1] + 3 and s.x + s.w <= box[1] + box[3] - 3)
        assert.is_true(s.y >= box[2] + 3 and s.y + s.h <= box[2] + box[4] - 3)
        assert.are.equal(s.x, math.floor(s.x))
        assert.are.equal(s.y, math.floor(s.y))
      end
      -- no overlap with a HUD plate: every rectangle too
      for _, p in ipairs(hud.PANELS) do
        for _, r in ipairs(out.rects) do
          assert.is_false(
            r[1] < p.x + p.w and r[1] + r[3] > p.x and r[2] < p.y + p.h and r[2] + r[4] > p.y,
            "overlay rectangle over a HUD panel"
          )
        end
      end
    end)
  end

  it("no two texts of an overlay overlap", function()
    for _, case in ipairs(CASES) do
      local out = record(overlays.draw, case[3])
      for i = 1, #out.texts do
        for j = i + 1, #out.texts do
          local a, b = out.texts[i], out.texts[j]
          assert.is_false(
            a.x < b.x + b.w and a.x + a.w > b.x and a.y < b.y + b.h and a.y + a.h > b.y,
            ("%s: %q overlaps %q"):format(case[1], a.s, b.s)
          )
        end
      end
    end
  end)

  it("the tally columns do not overlap and fit the box", function()
    local box = overlays.BOX.tally
    local cols = overlays.tally_columns(2)
    assert.is_true(cols[1][1] + cols[1][2] < cols[2][1])
    assert.is_true(cols[2][1] + cols[2][2] <= box[1] + box[3] - 3)
    cols = overlays.tally_columns(1)
    assert.is_true(cols[1][1] >= box[1] and cols[1][1] + cols[1][2] <= box[1] + box[3])
  end)
end)

describe("overlays: content", function()
  it(
    "the tally shows STAGE CLEAR, four archetype rows per player and the separate Grenade line",
    function()
      local out = record(overlays.tally, tally_data(2))
      assert.is_truthy(find(out.texts, "STAGE CLEAR"))
      assert.is_truthy(find(out.texts, "STAGE 02"))
      assert.is_truthy(find(out.texts, "PLAYER ONE"))
      assert.is_truthy(find(out.texts, "PLAYER TWO"))
      -- the 24 px unit sprites, in archetype order, once per player
      local names, units = {}, {}
      for _, s in ipairs(out.sprites) do
        if s.w == 24 then
          assert.are.equal(24, s.h)
          names[#names + 1] = s.name
          units[#units + 1] = s
        end
      end
      table.sort(names)
      assert.are.same(
        { "bastion", "bastion", "hammer", "hammer", "sentinel", "sentinel", "wasp", "wasp" },
        names
      )
      for _, s in ipairs(units) do
        if s.name == "bastion" then
          assert.are.equal("s4", s.variant)
        end
      end
      -- kills and points per row
      assert.is_truthy(find(out.texts, "x11")) -- P1 basic
      assert.is_truthy(find(out.texts, "1100"))
      assert.is_truthy(find(out.texts, "x10")) -- P2 basic
      assert.is_truthy(find(out.texts, "1000"))
      assert.is_truthy(find(out.texts, "400"))
      -- power-ups, stage and total score
      assert.is_truthy(find(out.texts, "POWER-UPS x2"))
      assert.is_truthy(find(out.texts, "004801"))
      assert.is_truthy(find(out.texts, "019801"))
      assert.is_truthy(find(out.texts, "019802"))
      -- the Grenade line is separate and says 0 PTS
      local g = find(out.texts, "GRENADE KILLS x3   0 PTS")
      assert.is_truthy(g)
      assert.are.equal("label", g.role)
      assert.is_truthy(find(out.texts, overlays.HINT_CONTINUE))
    end
  )

  it("the continue prompt shows only when ready", function()
    local d = tally_data(1)
    d.ready = false
    assert.is_nil(find(record(overlays.tally, d).texts, overlays.HINT_CONTINUE))
  end)

  it("game over names the reason, the stage reached, the final scores and R", function()
    local out = record(overlays.game_over, over_data("hq_destroyed", 2))
    assert.is_truthy(find(out.texts, "GAME OVER"))
    assert.is_truthy(find(out.texts, "HQ DESTROYED"))
    assert.is_truthy(find(out.texts, "STAGE 02 REACHED"))
    assert.is_truthy(find(out.texts, "001000"))
    assert.is_truthy(find(out.texts, "002000"))
    assert.is_truthy(find(out.texts, "PRESS R TO RESTART"))
    out = record(overlays.game_over, over_data("players_out", 1))
    assert.is_truthy(find(out.texts, "ALL TANKS LOST"))
    assert.is_nil(find(out.texts, "HQ DESTROYED"))
    assert.is_nil(find(out.texts, "PLAYER TWO"))
  end)

  it("campaign complete is provisional and shows final scores and kills", function()
    local out = record(overlays.campaign_complete, complete_data(2))
    assert.is_truthy(find(out.texts, "CAMPAIGN COMPLETE"))
    assert.is_truthy(find(out.texts, "PROVISIONAL"))
    assert.is_truthy(find(out.texts, "052001"))
    assert.is_truthy(find(out.texts, "052002"))
    assert.is_truthy(find(out.texts, "x40"))
    assert.is_truthy(find(out.texts, "x7"))
  end)

  it("a custom hint replaces the default", function()
    local d = over_data("players_out", 1)
    d.hint = "PRESS FIRE"
    local out = record(overlays.game_over, d)
    assert.is_truthy(find(out.texts, "PRESS FIRE"))
    assert.is_nil(find(out.texts, "PRESS R TO RESTART"))
  end)
end)

describe("overlays: wiring through the HUD", function()
  it("st.overlay is drawn after the panels instead of the G4 result overlay", function()
    local w = G.world({ players = 1 })
    w.outcome = "victory"
    local st = G.state(w, { overlay = tally_data(1) })
    local out = record(hud.draw, st)
    assert.is_truthy(find(out.texts, "STAGE CLEAR"))
    assert.is_nil(find(out.texts, hud.RESULT_HINT)) -- the G4 box is replaced
    st.overlay = nil
    out = record(hud.draw, st)
    assert.is_truthy(find(out.texts, hud.RESULT_HINT)) -- G4 behaviour without an overlay
  end)

  it("the overlay draws over the field, after every panel draw", function()
    local w = G.world({ players = 1 })
    local st = G.state(w, { overlay = over_data("hq_destroyed", 1) })
    local out = record(hud.draw, st)
    local last_panel, first_overlay
    for i, t in ipairs(out.texts) do
      if t.s == "ENEMY RESERVE" then
        last_panel = i -- the right panel's plate is the last panel draw
      elseif t.s == "GAME OVER" then
        first_overlay = i
      end
    end
    assert.is_true(first_overlay > last_panel)
    local _ = atlas
  end)
end)
