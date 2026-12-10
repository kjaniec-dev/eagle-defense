-- Level files: the pure, non-executing loader and its validation profiles
-- (G2 plan §11, decision G2-D6, TECHNICAL_DESIGN §9).
--
-- A level file is a data-only table literal, read only with
-- core/serialize.decode (it is never compiled, run or `require`d). The
-- simulation never reads files: callers pass the text (the app reads it with
-- love.filesystem.read, tests and tools with tools/lib/fs).
--
-- Map: 26 rows x 26 characters, one character per half-tile (2 x 2 cells).
--   terrain  . B S W F I   (+ X in arena files only)
--   markers  1 2 E H       each a 2 x 2 block of the same character
-- Markers are parsed row-major from the top-left: each unclaimed marker
-- character starts a block there whose other three characters must match.
-- A marker's cells are empty ground.
--
-- Profiles:
--   campaign  id 1..50, env, name, roster (sum 20), optional sequence (G4-D5:
--             20 characters over B F P A whose counts equal the roster);
--             exactly one 1, 2, H and
--             three E blocks in rows 0-1; no X; HQ at the bottom center
--             inside an intact brick enclosure; every E spawn reaches the HQ
--   arena     name, optional dummies (G1 target/turret entities); exactly
--             one 1 and one 2; no H, no E; X allowed

local serialize = require("src.core.serialize")
local units = require("src.sim.units")
local terrain = require("src.sim.terrain")
local arena = require("src.sim.arena")
local archetypes = require("src.sim.archetypes")
local geom = require("src.sim.geom")
local hash = require("src.core.hash")
local hqmod = require("src.sim.hq")

local M = {}

M.HALF = 26
M.MAX_BYTES = 32 * 1024
M.PROFILES = { campaign = true, arena = true }
M.ENVS = { classic = true, countryside = true, industrial = true, winter = true, stronghold = true }
M.ROSTER = { "basic", "fast", "power", "armor" }
M.ROSTER_TOTAL = 20
M.MARKERS = { ["1"] = true, ["2"] = true, E = true, H = true }
M.DUMMY_KINDS = { target = true, turret = true }
M.MAX_DUMMIES = 14 -- arena.MAX_ENTITIES minus the two players

-- HQ position (half-tiles, 0-based column, row) and its brick enclosure,
-- re-exported unchanged from src/sim/hq.lua (the single source, G5_PLAN
-- §5.6.1).
M.HQ_POS = { 12, 24 }
M.HQ_ENCLOSURE = hqmod.ENCLOSURE

local KEYS = {
  campaign = { id = true, env = true, name = true, roster = true, map = true, sequence = true },
  arena = { name = true, map = true, dummies = true },
}

local HALF_U = units.SNAP -- one half-tile in u

-- Problem messages (tests/fixtures/levels/invalid/ match on them).
local NOT_A_BLOCK = "map row %d col %d: marker %q is not a complete 2 x 2 block"
local NO_X = "map row %d col %d: X (test block) is not allowed in campaign levels"
local ENEMY_ROW = "markers: enemy spawn at row %d col %d must be in rows 0-1"
local HQ_AT = "hq: must be at row %d col %d (bottom center), got row %d col %d"
local UNREACHABLE = "reachability: enemy spawn %d (row %d col %d) cannot reach the HQ"

local function is_int(v)
  return type(v) == "number" and v == math.floor(v)
end

-- A key as written in a level file: "name" for strings, [n] for numbers.
-- Keys are never converted between types, so the string "1" is not the
-- array index 1 (review P2-1).
local function key_text(k)
  if type(k) == "string" then
    return ("%q"):format(k)
  end
  return "[" .. tostring(k) .. "]"
end

-- Appends one problem per offending key, in sorted order (pairs order is
-- not deterministic, the reported problems are).
local function report_keys(bad, fmt, problems)
  table.sort(bad)
  for _, k in ipairs(bad) do
    problems[#problems + 1] = fmt:format(k)
  end
end

-- Strict array check (review P2-1): every key must be a number that is an
-- integer index 1..n, where n is the number of keys, so the table is
-- exactly the contiguous list t[1..n]: no string keys (not even "1"), no
-- holes, no extra keys. Returns n, or nil after reporting each bad key with
-- `fmt` (one %s for the key).
local function list_length(t, fmt, problems)
  local count = 0
  for _ in pairs(t) do
    count = count + 1
  end
  local bad = {}
  for k in pairs(t) do
    if type(k) ~= "number" or not is_int(k) or k < 1 or k > count then
      bad[#bad + 1] = key_text(k)
    end
  end
  if #bad > 0 then
    report_keys(bad, fmt, problems)
    return nil
  end
  return count
end

-- Strict record check: every key must be one of the allowed field names
-- (strings). Reports each other key with `fmt`.
local function check_fields(t, allowed, fmt, problems)
  local bad = {}
  for k in pairs(t) do
    if type(k) ~= "string" or not allowed[k] then
      bad[#bad + 1] = key_text(k)
    end
  end
  report_keys(bad, fmt, problems)
  return #bad == 0
end

-- Reads the 26 x 26 character grid. Returns grid[r][c] (0-based) or nil.
local function read_map(map, problems)
  if type(map) ~= "table" then
    problems[#problems + 1] = ("map: %d rows expected"):format(M.HALF)
    return nil
  end
  local n = list_length(map, "map: unexpected key %s (a list of rows expected)", problems)
  if not n then
    return nil
  end
  if n ~= M.HALF then
    problems[#problems + 1] = ("map: %d rows expected"):format(M.HALF)
    return nil
  end
  local grid = {}
  local ok = true
  for r = 1, M.HALF do
    local row = map[r]
    if type(row) ~= "string" or #row ~= M.HALF then
      problems[#problems + 1] = ("map row %d: %d characters expected"):format(r - 1, M.HALF)
      ok = false
    else
      grid[r - 1] = {}
      for c = 1, M.HALF do
        grid[r - 1][c - 1] = row:sub(c, c)
      end
    end
  end
  return ok and grid or nil
end

-- Claims the 2 x 2 marker blocks. Returns { ch = { {c, r}, ... } } in
-- row-major order of their top-left half-tiles.
local function parse_markers(grid, problems)
  local claimed, blocks = {}, { ["1"] = {}, ["2"] = {}, E = {}, H = {} }
  for r = 0, M.HALF - 1 do
    claimed[r] = {}
  end
  for r = 0, M.HALF - 1 do
    for c = 0, M.HALF - 1 do
      local ch = grid[r][c]
      if M.MARKERS[ch] and not claimed[r][c] then
        local ok = r + 1 < M.HALF and c + 1 < M.HALF
        if ok then
          for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { 1, 1 } }) do
            local rr, cc = r + d[2], c + d[1]
            ok = ok and grid[rr][cc] == ch and not claimed[rr][cc]
          end
        end
        if ok then
          for dr = 0, 1 do
            for dc = 0, 1 do
              claimed[r + dr][c + dc] = true
            end
          end
          local list = blocks[ch]
          list[#list + 1] = { c, r }
        else
          problems[#problems + 1] = (NOT_A_BLOCK):format(r, c, ch)
          claimed[r][c] = true -- report each stray character once
        end
      end
    end
  end
  return blocks
end

-- Builds the 52 x 52 cell array. Marker characters become empty ground.
local function build_cells(grid, profile, problems)
  local n = units.CELLS
  local cells = {}
  for i = 1, n * n do
    cells[i] = terrain.EMPTY
  end
  for r = 0, M.HALF - 1 do
    for c = 0, M.HALF - 1 do
      local ch = grid[r][c]
      local code = terrain.CHAR[ch]
      if M.MARKERS[ch] then
        code = terrain.EMPTY
      elseif code == nil then
        problems[#problems + 1] = ("map row %d col %d: unknown character %q"):format(r, c, ch)
        code = terrain.EMPTY
      elseif code == terrain.CODE.block and profile == "campaign" then
        problems[#problems + 1] = (NO_X):format(r, c)
      end
      for dr = 0, 1 do
        for dc = 0, 1 do
          cells[(r * 2 + dr) * n + c * 2 + dc + 1] = code
        end
      end
    end
  end
  return cells
end

-- Overlap of two 2 x 2 half-tile boxes given by their top-left half-tiles.
local function boxes_overlap(a, b)
  return a[1] < b[1] + 2 and b[1] < a[1] + 2 and a[2] < b[2] + 2 and b[2] < a[2] + 2
end

-- Campaign reachability (GAME_DESIGN §5): a 4-neighbour search over the
-- top-left half-tiles of 2 x 2 tank boxes, where S and W block and every
-- other character is passable. True when the box reaches a position that
-- overlaps the HQ.
function M.reachable(grid, from, hq)
  local function free(c, r)
    if c < 0 or r < 0 or c > M.HALF - 2 or r > M.HALF - 2 then
      return false
    end
    for dr = 0, 1 do
      for dc = 0, 1 do
        local ch = grid[r + dr][c + dc]
        if ch == "S" or ch == "W" or ch == "X" then
          return false
        end
      end
    end
    return true
  end
  local seen = { [from[2] * M.HALF + from[1]] = true }
  local queue, head = { from }, 1
  while head <= #queue do
    local p = queue[head]
    head = head + 1
    if boxes_overlap(p, hq) then
      return true
    end
    for _, d in ipairs({ { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }) do
      local c, r = p[1] + d[1], p[2] + d[2]
      local key = r * M.HALF + c
      if not seen[key] and free(c, r) then
        seen[key] = true
        queue[#queue + 1] = { c, r }
      end
    end
  end
  return false
end

-- The two tank-position graphs of V-S (see below): returns
-- { nodes = 25, open = {...}, closed = {...}, touches = {...} }, each table
-- indexed 1.. row-major over node (i, j) (index j * nodes + i + 1):
-- open / closed say whether the node is passable in G_open / G_closed,
-- touches whether its box overlaps an enclosure block.
function M.enclosure_graphs(cells, hq)
  local nodes = M.HALF - 1
  local half = units.SNAP
  local tank = units.TANK
  local n = units.CELLS
  local steel_blocks = terrain.BLOCKS_TANKS[terrain.CODE.steel + 1]
  local brick = terrain.CODE.brick
  local enclosure_cell = {}
  for _, idx in ipairs(hqmod.enclosure_cells()) do
    enclosure_cell[idx] = true
  end
  -- Tank-blocking, brick excepted (it can be shot away), as in `reachable`.
  local function blocks_tank(idx, closed)
    if closed and enclosure_cell[idx] then
      return steel_blocks
    end
    local code = cells[idx]
    return terrain.BLOCKS_TANKS[code + 1] and code ~= brick
  end
  local open_ok, closed_ok, touches = {}, {}, {}
  for j = 0, nodes - 1 do
    for i = 0, nodes - 1 do
      local k = j * nodes + i + 1
      local x, y = i * half, j * half
      local open = not geom.overlaps(x, y, tank, tank, hq.x, hq.y, hqmod.SIZE, hqmod.SIZE)
      local closed, touch = open, false
      for cy = j * 2, j * 2 + 3 do
        for cx = i * 2, i * 2 + 3 do
          local idx = cy * n + cx + 1
          touch = touch or enclosure_cell[idx] == true
          open = open and not blocks_tank(idx, false)
          closed = closed and not blocks_tank(idx, true)
        end
      end
      open_ok[k], closed_ok[k], touches[k] = open, closed, touch
    end
  end
  return { nodes = nodes, open = open_ok, closed = closed_ok, touches = touches }
end

-- V-S (G5_PLAN §5.6.8, F2): closing the HQ enclosure must not disconnect
-- the map. Tank positions are the nodes of the 4-neighbour grid on the
-- half-tile lattice (HALF - 1 = 25 per axis; node (i, j) is the tank box
-- 256 x 256 u at (128 i, 128 j)). A node is passable when its box overlaps
-- no tank-blocking terrain other than brick (steel, water and block stop
-- tanks; brick can be shot away) and does not overlap the HQ box. G_open
-- takes the cells as the map has them (the enclosure is brick, passable);
-- G_closed treats the eight enclosure blocks as steel. A non-enclosure
-- node overlaps none of the eight blocks. Rule: any two non-enclosure
-- nodes in one component of G_open lie in one component of G_closed. It
-- compares components, not reachability from the spawns, because a union
-- over the spawns cannot see a split between two regions that each hold a
-- spawn. `cells` is the 52 x 52 cell array, `hq` the HQ top-left in u
-- ({ x, y }). Returns a list of problems (empty when V-S holds), in row-major
-- order of the offending nodes.
function M.check_enclosure_connectivity(cells, hq)
  local g = M.enclosure_graphs(cells, hq)
  local nodes = g.nodes
  local open_ok, closed_ok, touches = g.open, g.closed, g.touches
  -- Component labelling (flood fill in row-major seed order, so labels are
  -- deterministic).
  local function label(passable)
    local comp, count = {}, 0
    for k = 1, nodes * nodes do
      if passable[k] and not comp[k] then
        count = count + 1
        comp[k] = count
        local stack = { k }
        while #stack > 0 do
          local cur = stack[#stack]
          stack[#stack] = nil
          local i, j = (cur - 1) % nodes, math.floor((cur - 1) / nodes)
          for _, d in ipairs({ { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }) do
            local ni, nj = i + d[1], j + d[2]
            if ni >= 0 and nj >= 0 and ni < nodes and nj < nodes then
              local nk = nj * nodes + ni + 1
              if passable[nk] and not comp[nk] then
                comp[nk] = count
                stack[#stack + 1] = nk
              end
            end
          end
        end
      end
    end
    return comp
  end
  local open_comp, closed_comp = label(open_ok), label(closed_ok)
  -- Per open component: the closed component of its first non-enclosure
  -- node, and every non-enclosure node whose closed component differs.
  local first, problems = {}, {}
  local reported = {}
  for k = 1, nodes * nodes do
    local oc = open_comp[k]
    if oc and not touches[k] then
      local cc = closed_comp[k] -- a non-enclosure open node is also closed-passable
      if first[oc] == nil then
        first[oc] = { k = k, cc = cc }
      elseif first[oc].cc ~= cc then
        local rep = reported[oc .. ":" .. cc]
        if not rep then
          reported[oc .. ":" .. cc] = true
          local a = first[oc].k
          problems[#problems + 1] = (
            "enclosure: closing the HQ enclosure disconnects tank positions"
            .. " (half-tile col %d row %d and col %d row %d are connected now, not when steel)"
          ):format(
            (a - 1) % nodes,
            math.floor((a - 1) / nodes),
            (k - 1) % nodes,
            math.floor((k - 1) / nodes)
          )
        end
      end
    end
  end
  return problems
end

local function check_header(data, profile, problems)
  check_fields(data, KEYS[profile], profile .. ": unknown key %s", problems)
  if profile == "arena" then
    -- an arena's name is its file name (levels/arenas/<name>.lua)
    if type(data.name) ~= "string" or not data.name:match("^[%w_]+$") or #data.name > 40 then
      problems[#problems + 1] = "name: identifier expected (letters, digits, _; at most 40)"
    end
  elseif
    type(data.name) ~= "string"
    or not data.name:match("^[%w][%w _'%-]*$")
    or #data.name > 40
  then
    -- a campaign level's display name, e.g. "Opening Gate" (TECHNICAL_DESIGN §9)
    problems[#problems + 1] = "name: 1..40 characters expected (letters, digits, space, _ ' -)"
  end
  if profile ~= "campaign" then
    return
  end
  if not is_int(data.id) or data.id < 1 or data.id > 50 then
    problems[#problems + 1] = "id: integer 1..50 expected"
  end
  if not M.ENVS[data.env] then
    problems[#problems + 1] =
      "env: one of classic, countryside, industrial, winter, stronghold expected"
  end
  local roster = data.roster
  if type(roster) ~= "table" then
    problems[#problems + 1] = "roster: table expected"
    return
  end
  local sum, known = 0, {}
  for _, k in ipairs(M.ROSTER) do
    known[k] = true
    local v = roster[k]
    if not is_int(v) or v < 0 then
      problems[#problems + 1] = ("roster.%s: integer >= 0 expected"):format(k)
    else
      sum = sum + v
    end
  end
  check_fields(roster, known, "roster: unknown key %s", problems)
  if sum ~= M.ROSTER_TOTAL then
    problems[#problems + 1] = ("roster: %d enemies expected, got %d"):format(M.ROSTER_TOTAL, sum)
  end
  M.check_sequence(data.sequence, roster, problems)
end

-- The optional spawn order (G4-D5): nil, or a string of ROSTER_TOTAL
-- characters over B F P A (basic, fast, power, armor) whose counts equal
-- the roster's.
function M.check_sequence(seq, roster, problems)
  if seq == nil then
    return
  end
  if type(seq) ~= "string" then
    problems[#problems + 1] = "sequence: string expected"
    return
  end
  if #seq ~= M.ROSTER_TOTAL then
    problems[#problems + 1] = ("sequence: %d characters expected, got %d"):format(
      M.ROSTER_TOTAL,
      #seq
    )
    return
  end
  local counts = {}
  for i = 1, #seq do
    local name = archetypes.CHAR[seq:sub(i, i)]
    if not name then
      problems[#problems + 1] = ("sequence: character %d %q is not one of B F P A"):format(
        i,
        seq:sub(i, i)
      )
      return
    end
    counts[name] = (counts[name] or 0) + 1
  end
  for _, k in ipairs(M.ROSTER) do
    local want = type(roster) == "table" and roster[k] or nil
    if is_int(want) and (counts[k] or 0) ~= want then
      problems[#problems + 1] = ("sequence: %d %s expected (roster), got %d"):format(
        want,
        k,
        counts[k] or 0
      )
    end
  end
end

local function check_markers(blocks, profile, problems)
  local want = profile == "campaign" and { ["1"] = 1, ["2"] = 1, H = 1, E = 3 }
    or { ["1"] = 1, ["2"] = 1, H = 0, E = 0 }
  for _, ch in ipairs({ "1", "2", "E", "H" }) do
    local got = #blocks[ch]
    if got ~= want[ch] then
      problems[#problems + 1] = ("markers: %d %q block(s) expected, got %d"):format(
        want[ch],
        ch,
        got
      )
    end
  end
  if profile == "campaign" then
    for _, e in ipairs(blocks.E) do
      if e[2] ~= 0 then
        problems[#problems + 1] = (ENEMY_ROW):format(e[2], e[1])
      end
    end
  end
end

local function check_hq(grid, cells, blocks, problems)
  local hq = blocks.H[1]
  if not hq then
    return
  end
  local before = #problems
  if hq[1] ~= M.HQ_POS[1] or hq[2] ~= M.HQ_POS[2] then
    problems[#problems + 1] = (HQ_AT):format(M.HQ_POS[2], M.HQ_POS[1], hq[2], hq[1])
    return
  end
  for _, p in ipairs(M.HQ_ENCLOSURE) do
    if grid[p[2]][p[1]] ~= "B" then
      problems[#problems + 1] = ("hq: enclosure half-tile row %d col %d must be B"):format(
        p[2],
        p[1]
      )
    end
  end
  for i, e in ipairs(blocks.E) do
    if not M.reachable(grid, e, hq) then
      problems[#problems + 1] = (UNREACHABLE):format(i, e[2], e[1])
    end
  end
  -- (A marker box on an enclosure half-tile replaces its "B", so the check
  -- above already rejects a spawn that overlaps the enclosure, G5_PLAN
  -- §5.6.8 item 2.) V-S only runs on a map whose enclosure is as required.
  if #problems == before then
    for _, p in
      ipairs(M.check_enclosure_connectivity(cells, { x = hq[1] * HALF_U, y = hq[2] * HALF_U }))
    do
      problems[#problems + 1] = p
    end
  end
end

local DUMMY_FIELDS = { kind = true, x = true, y = true, facing = true }

-- Dummies (arena profile): { kind, x, y (half-tiles), facing }, not on
-- tank-blocking terrain and not overlapping markers or each other. `list`
-- is nil when the field is absent; any other non-table value (false, a
-- string, ...) is an error, and the table must be a strict list.
local function read_dummies(list, cells, blocks, problems)
  local out = {}
  if list == nil then
    return out
  end
  local bad_list = ("dummies: list of at most %d expected"):format(M.MAX_DUMMIES)
  if type(list) ~= "table" then
    problems[#problems + 1] = bad_list
    return out
  end
  local n = list_length(list, "dummies: unexpected key %s (a list expected)", problems)
  if not n then
    return out
  end
  if n > M.MAX_DUMMIES then
    problems[#problems + 1] = bad_list
    return out
  end
  local markers = {}
  for _, ch in ipairs({ "1", "2", "E", "H" }) do
    for _, b in ipairs(blocks[ch]) do
      markers[#markers + 1] = b
    end
  end
  for i = 1, n do
    local d = list[i]
    local where = ("dummy %d"):format(i)
    local ok = type(d) == "table"
      and M.DUMMY_KINDS[d.kind]
      and is_int(d.x)
      and is_int(d.y)
      and d.x >= 0
      and d.y >= 0
      and d.x <= M.HALF - 2
      and d.y <= M.HALF - 2
      and units.DIRS[d.facing] ~= nil
    if not ok then
      problems[#problems + 1] = where
        .. ": kind (target, turret), x, y (0.."
        .. (M.HALF - 2)
        .. ") and facing required"
    else
      check_fields(d, DUMMY_FIELDS, where .. ": unknown key %s", problems)
      local box = { d.x, d.y }
      if
        terrain.box_hits(
          cells,
          d.x * HALF_U,
          d.y * HALF_U,
          units.TANK,
          units.TANK,
          terrain.BLOCKS_TANKS
        )
      then
        problems[#problems + 1] = where .. ": overlaps tank-blocking terrain"
      end
      for _, m in ipairs(markers) do
        if boxes_overlap(box, m) then
          problems[#problems + 1] = ("%s: overlaps the marker at row %d col %d"):format(
            where,
            m[2],
            m[1]
          )
        end
      end
      for j, o in ipairs(out) do
        if boxes_overlap(box, { o.x / HALF_U, o.y / HALF_U }) then
          problems[#problems + 1] = ("%s: overlaps dummy %d"):format(where, j)
        end
      end
      out[#out + 1] = { kind = d.kind, x = d.x * HALF_U, y = d.y * HALF_U, facing = d.facing }
    end
  end
  return out
end

-- Parses level text with a profile ("campaign" or "arena"). Returns the
-- battlefield
--   { name, cells, entities, hq, enemy_spawns, meta }
-- (entities: the players as slots 1 and 2, facing up, then dummies; hq and
-- enemy_spawns are top-left positions in u, ignored by world.new until G4;
-- meta = { profile, id, env, roster }), or nil and a list of problems.
function M.parse(text, profile)
  assert(M.PROFILES[profile], "level: unknown profile " .. tostring(profile))
  local data, err = serialize.decode(text, { max_bytes = M.MAX_BYTES })
  if data == nil then
    return nil, { "level: " .. tostring(err) }
  end
  if type(data) ~= "table" then
    return nil, { "level: table expected" }
  end
  local problems = {}
  check_header(data, profile, problems)
  local grid = read_map(data.map, problems)
  if not grid then
    return nil, problems
  end
  local blocks = parse_markers(grid, problems)
  local cells = build_cells(grid, profile, problems)
  check_markers(blocks, profile, problems)
  if profile == "campaign" then
    check_hq(grid, cells, blocks, problems)
  end
  -- (not `profile == "arena" and data.dummies or nil`: that would turn
  -- dummies = false into "absent", review P2-1)
  local dummies_field = nil
  if profile == "arena" then
    dummies_field = data.dummies
  end
  local dummies = read_dummies(dummies_field, cells, blocks, problems)
  if #problems > 0 then
    return nil, problems
  end
  local entities = {}
  for slot, ch in ipairs({ "1", "2" }) do
    local b = blocks[ch][1]
    entities[slot] =
      { kind = "player", slot = slot, x = b[1] * HALF_U, y = b[2] * HALF_U, facing = "up" }
  end
  for _, d in ipairs(dummies) do
    entities[#entities + 1] = d
  end
  local spawns = {}
  for i, e in ipairs(blocks.E) do
    spawns[i] = { x = e[1] * HALF_U, y = e[2] * HALF_U, facing = "down" }
  end
  local hq = blocks.H[1]
  return {
    name = data.name,
    cells = cells,
    entities = entities,
    hq = hq and { x = hq[1] * HALF_U, y = hq[2] * HALF_U } or nil,
    enemy_spawns = spawns,
    meta = {
      profile = profile,
      id = data.id,
      env = data.env,
      roster = data.roster,
      sequence = data.sequence,
    },
  }
end

-- Stage identity (G4 C5): 8-hex hash of the authoritative campaign content
-- of a parsed campaign battlefield and the player count: cells, player
-- spawns, HQ, enemy spawn points in order, roster counts, the optional
-- sequence and the level id. Stage replays record it; the runner refuses a
-- replay whose id differs.
function M.stage_id(built, players)
  assert(built.meta and built.meta.profile == "campaign", "level: stage_id of a campaign level")
  assert(players == 1 or players == 2, "level: players must be 1 or 2")
  local h = hash.new()
  h:str("stage"):int(built.meta.id):int(players)
  h:str(arena.id(built))
  h:int(built.hq.x):int(built.hq.y)
  h:int(#built.enemy_spawns)
  for _, e in ipairs(built.enemy_spawns) do
    h:int(e.x):int(e.y)
  end
  for _, k in ipairs(M.ROSTER) do
    h:int(built.meta.roster[k])
  end
  h:str(built.meta.sequence or "")
  return h:hex()
end

-- The file name of campaign level `id` (levels/NN.lua).
function M.stage_file(id)
  assert(is_int(id) and id >= 1 and id <= 50, "level: stage id 1..50")
  return ("levels/%02d.lua"):format(id)
end

-- Parses campaign level `id` read through `read(id) -> text` and checks
-- that the file declares that id. Raises on failure.
function M.load_stage(id, read)
  assert(type(read) == "function", "level: stage " .. tostring(id) .. " needs a level reader")
  local text, err = read(id)
  if not text then
    error(("level: cannot read stage %s: %s"):format(tostring(id), tostring(err)), 0)
  end
  local built, problems = M.parse(text, "campaign")
  if not built then
    error(("level: stage %s: %s"):format(tostring(id), table.concat(problems, "; ")), 0)
  end
  if built.meta.id ~= id then
    error(("level: %s declares id %s"):format(M.stage_file(id), tostring(built.meta.id)), 0)
  end
  return built
end

-- Resolves an arena name to a built battlefield (G2 plan §11 selection
-- rule): a config arena uses the G1 loader; any other name is read through
-- `read(name) -> text` (levels/arenas/<name>.lua) and parsed with the arena
-- profile, and its `name` must equal the requested one. Raises on failure.
function M.load_arena(name, read)
  assert(type(name) == "string" and name:match("^[%w_]+$"), "level: invalid arena name")
  if arena.is_config(name) then
    return arena.load(name)
  end
  assert(type(read) == "function", "level: arena " .. name .. " needs a level reader")
  local text, err = read(name)
  if not text then
    error(("level: cannot read arena %s: %s"):format(name, tostring(err)), 0)
  end
  local built, problems = M.parse(text, "arena")
  if not built then
    error(("level: arena %s: %s"):format(name, table.concat(problems, "; ")), 0)
  end
  if built.name ~= name then
    error(("level: arena file %s declares name %s"):format(name, built.name), 0)
  end
  return built
end

return M
