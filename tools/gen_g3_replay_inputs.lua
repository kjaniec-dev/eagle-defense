-- Generates the InputFrames of the G3 showcase golden replay (one-off
-- authoring aid, kept for provenance; G3 plan §8.4). It writes the fixture
-- with empty checkpoints; then run
--   luajit tools/update_goldens.lua tests/fixtures/replays/g3_showcase.lua
-- to compute them.
--   luajit tools/gen_g3_replay_inputs.lua
-- It writes only tests/fixtures/replays/g3_showcase.lua. Running it again
-- overwrites that fixture, which is a golden regeneration and must be
-- called out in the PR.
--
-- The route is goal-driven, as in tools/gen_g2_replay_inputs.lua: each
-- segment drives a tank until a position (or contact) is reached, and each
-- shooting segment fires until its goal (a dummy hit count, a destroyed
-- cell) is observed, against a live simulation of the showcase arena at the
-- committed tuning. The generator asserts the intermediate positions and
-- outcomes it relies on. The fixture records the arena_id of
-- levels/arenas/g3_showcase.lua (G2 clarification C3) and player_level 3
-- (what F7 records: power shots break steel; brick strips are the same as
-- at level 0).
package.path = "./?.lua;" .. package.path
local frozen = require("tools.lib.frozen")
local replay = require("src.sim.replay")
local serialize = require("src.core.serialize")
local tuning = require("src.sim.tuning")
local sim = require("src.sim.sim")
local level = require("src.sim.level")
local arena = require("src.sim.arena")
local terrain = require("src.sim.terrain")
local levels = require("tools.lib.levels")

local ARENA = "g3_showcase"
local NAME = "g3_showcase"
local PLAYER_LEVEL = 3
local ACTIVE = tuning.load()
local BUILT = level.load_arena(ARENA, levels.read_arena)
local ARENA_ID = arena.id(BUILT)

-- Tank ids: P1, P2, then the dummies in the level's order.
local SENTINEL, WASP, HAMMER, BASTION, TURRET = 3, 4, 5, 6, 7

local G = {}
G.__index = G

local function new(name, desc, player_level)
  local g = setmetatable({ name = name, desc = desc, codes = {}, level = player_level }, G)
  g.w = sim.new({ arena = BUILT, tuning = ACTIVE.values, seed = 1, player_level = player_level })
  return g
end

-- One tick. p1/p2 = nil or { dir = ..., press = bool }.
function G:tick(p1, p2)
  local frame = {}
  for i, spec in ipairs({ p1 or {}, p2 or {} }) do
    frame[i] = { dir = spec.dir, fire = spec.press == true, fire_pressed = spec.press == true }
  end
  self.codes[#self.codes + 1] = replay.encode_frame(frame)
  sim.step(self.w, frame)
  local bad = sim.violations(self.w)
  assert(#bad == 0, self.name .. ": " .. table.concat(bad, "; "))
  self.w.events:drain()
end

function G:tank(slot)
  return self.w.tanks[slot]
end

local function spec_for(slot, mine, other)
  if slot == 1 then
    return mine, other
  end
  return other, mine
end

-- Drives tank `slot` in `dir` until cond(t) holds (at most `max` ticks).
function G:drive(slot, dir, cond, max)
  local t = self:tank(slot)
  for _ = 1, max or 2000 do
    if cond(t) then
      return
    end
    self:tick(spec_for(slot, { dir = dir }, nil))
  end
  error(
    ("%s: P%d did not reach its goal driving %s (at %d,%d)"):format(self.name, slot, dir, t.x, t.y)
  )
end

-- Drives until the tank stops moving (contact).
function G:drive_to_contact(slot, dir, max)
  local t = self:tank(slot)
  for _ = 1, max or 2000 do
    local x, y = t.x, t.y
    self:tick(spec_for(slot, { dir = dir }, nil))
    if t.x == x and t.y == y and not t.slide_dir then
      return
    end
  end
  error(("%s: P%d never reached contact driving %s"):format(self.name, slot, dir))
end

function G:wait(n)
  for _ = 1, n do
    self:tick()
  end
end

-- Waits until tank `slot` has no bullet in flight (at most `max` ticks).
function G:wait_bullets(slot, max)
  for _ = 1, max or 600 do
    local busy = false
    for _, b in ipairs(self.w.bullets) do
      busy = busy or b.owner == slot
    end
    if not busy then
      return
    end
    self:tick()
  end
  error(self.name .. ": bullets never cleared")
end

-- One tick of input `dir` for tank `slot`: it turns (snapping to the grid
-- like any move) and moves at most one step.
function G:turn(slot, dir)
  self:tick(spec_for(slot, { dir = dir }, nil))
end

-- Fires one shot at a time with tank `slot` in its current facing, waiting
-- for each bullet to finish, until done() holds (at most `max` shots).
function G:shoot_until(slot, done, max)
  for _ = 1, max or 20 do
    if done() then
      return
    end
    self:tick(spec_for(slot, { press = true }, nil))
    self:wait_bullets(slot)
  end
  assert(done(), ("%s: P%d did not reach its shooting goal"):format(self.name, slot))
end

-- Releases the input: the slide starts on the first idle tick (it must,
-- the tank having just moved on ice) and runs to its end.
function G:let_slide(slot)
  local t = self:tank(slot)
  self:tick()
  assert(
    t.slide_dir,
    ("%s: P%d did not start a slide (tick %d)"):format(self.name, slot, self.w.tick)
  )
  for _ = 1, 200 do
    if not t.slide_dir then
      return
    end
    self:tick()
  end
  error(self.name .. ": slide never ended")
end

function G:at(slot, x, y)
  local t = self:tank(slot)
  assert(
    (x == nil or t.x == x) and (y == nil or t.y == y),
    ("%s: P%d at %d,%d, expected %s,%s (tick %d)"):format(
      self.name,
      slot,
      t.x,
      t.y,
      tostring(x),
      tostring(y),
      self.w.tick
    )
  )
end

function G:write()
  local t = {
    format = 1,
    name = self.name,
    description = self.desc,
    arena = ARENA,
    arena_id = ARENA_ID,
    player_level = self.level,
    seed = 1,
    tuning_id = "00000000",
    tuning_version = ACTIVE.version,
    debug_tuned = false,
    checkpoint_every = 60,
    frames = replay.compress(self.codes),
    checkpoints = {},
  }
  local f = assert(frozen.open_write("tests/fixtures/replays/" .. self.name .. ".lua"))
  f:write(serialize.encode(t))
  f:close()
  print(self.name, #self.codes, #t.frames, "ticks / runs")
end

local function y_le(v)
  return function(t)
    return t.y <= v
  end
end
local function x_le(v)
  return function(t)
    return t.x <= v
  end
end
local function x_ge(v)
  return function(t)
    return t.x >= v
  end
end

-- Half-tile -> u.
local function h(n)
  return n * 128
end

-- Drives tank `slot` horizontally to the grid column x (u): it stops within
-- one step of x, and the next vertical move snaps it onto x.
local function to_column(g, slot, x)
  if g:tank(slot).x < x then
    g:drive(slot, "right", x_ge(x))
  else
    g:drive(slot, "left", x_le(x))
  end
end

-- Number of cells of terrain `kind` in the world.
local function count(g, kind)
  local code, n = terrain.CODE[kind], 0
  for _, c in ipairs(g.w.cells) do
    if c == code then
      n = n + 1
    end
  end
  return n
end

local function hits_at_least(g, id, n)
  return function()
    return g.w.tanks[id].hits >= n
  end
end

-- The firing line (rows 12-13, y 1536) is below the turret lane (rows
-- 10-11); the turret's shots never reach a tank there.
local FIRING_Y = h(12)

local g = new(
  NAME,
  "Level 3 (power shots). The G3 showcase: P2 shoots the bottom-right brick wall "
    .. "point-blank; P1 drives onto the ice field and slides, then from the firing line "
    .. "below the turret lane shoots through the partial brick row and the brick wall into "
    .. "the Sentinel-skinned dummy and breaks the steel wall in front of the Wasp-skinned "
    .. "dummy; P2 shoots through the forest and across the pond into the Hammer-skinned "
    .. "dummy and digs through brick into the Bastion-skinned dummy. The turret fires "
    .. "through the forest into its brick block on its schedule.",
  PLAYER_LEVEL
)

-- P2: up beside the bottom-right brick wall (rows 22-23), right into it
-- (contact at col 19), two point-blank shots.
g:drive(2, "up", y_le(h(22) + 6))
g:drive_to_contact(2, "right")
g:at(2, h(17), nil)
local brick0 = count(g, "brick")
g:shoot_until(2, function()
  return count(g, "brick") <= brick0 - 16
end, 4)

-- P1: left along the spawn rows to column 2, up onto the ice field and
-- released: a slide.
to_column(g, 1, h(2))
g:drive(1, "up", y_le(h(19)))
g:at(1, h(2), nil)
g:let_slide(1)
assert(g:tank(1).y < h(19), "the slide carried P1 further up")
-- on up to the firing line; released on plain ground (no slide)
g:drive(1, "up", y_le(FIRING_Y + 6))
g:at(1, h(2), nil)

-- P1 at the Sentinel: through the partial row (row 7) and the wall (row 6)
local partial = (7 * 2) * 52 + 3 * 2 + 1 -- top-left cell of the half-tile brick at row 7 col 3
assert(g.w.cells[partial] == terrain.CODE.brick)
g:turn(1, "up")
g:at(1, h(2), nil)
assert(g:tank(1).y > h(12) - 8, "P1 left the firing line")
g:shoot_until(1, hits_at_least(g, SENTINEL, 2), 12)
assert(g.w.cells[partial] ~= terrain.CODE.brick, "the partial brick piece was destroyed")

-- P1 along the firing line to column 8, at the Wasp: power shots break the
-- steel wall (rows 6-7), then hit the dummy
to_column(g, 1, h(8))
g:turn(1, "up")
g:at(1, h(8), nil)
local steel0 = count(g, "steel")
g:shoot_until(1, hits_at_least(g, WASP, 2), 12)
assert(count(g, "steel") < steel0, "the Wasp's steel wall was broken")

-- P2: back down out of the wall's reach, over to column 16 and up to the
-- line below the forest (rows 14-15), at the Hammer: through the forest
-- and across the pond.
g:drive(2, "left", x_le(h(16)))
g:drive(2, "up", y_le(h(14) + 6))
g:at(2, h(16), nil)
g:shoot_until(2, hits_at_least(g, HAMMER, 2), 8)

-- P2 right along rows 14-15 to column 22, at the Bastion: through its
-- brick wall (rows 6-7) past the turret's front.
to_column(g, 2, h(22))
g:turn(2, "up")
g:at(2, h(22), nil)
g:shoot_until(2, hits_at_least(g, BASTION, 2), 12)

-- One more same-tick volley at the Wasp and the Bastion (both flash), while
-- the turret keeps firing into its lane.
g:wait(20)
g:tick({ press = true }, { press = true })
g:wait_bullets(1)
g:wait_bullets(2)
g:wait(60)
assert(g.w.tanks[TURRET].hits == 0, "nobody shoots the turret")
g:write()
