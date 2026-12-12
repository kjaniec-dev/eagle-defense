-- Presentation purity: static check (G3 plan §7.5). Presentation modules
-- (src/render, plus src/audio and src/ui once they exist) read the world and
-- the drained events; they must never be able to change simulation state.
-- tools/check_boundaries.lua (purity of src/core and src/sim) is a separate
-- check and is unchanged. The runtime proof is
-- tests/app/presentation_purity_spec.lua; this check catches the obvious
-- mistakes at the source level, before any replay runs.
--
-- Rules (each problem is reported as "path:line: message"):
--   1. require of a simulation module is allowed only for the read-only
--      helpers in M.SIM_READ_ONLY (contract constants and pure functions).
--      Every other src.sim module is refused; the mutators (M.SIM_MUTATORS)
--      are listed with a reason. tests/tools/render_purity_spec.lua fails
--      when a src/sim file is in neither list, so a new sim module must be
--      classified before presentation can use it.
--   2. A require whose module name is not a string literal, and any use of
--      package.loaded / package.preload, is refused (it would bypass rule 1).
--   3. Calling a field named `step` (`x.step(...)`, `x:step(...)`) is
--      refused: sim.step is the only simulation mutator. A presentation
--      helper must not use that name.
--   4. Assigning into world state is refused: an assignment target that
--      starts at, or passes through, a world name (M.WORLD_NAMES: world,
--      sim, w) and then indexes further, e.g. `world.tick = 1`,
--      `w.tanks[1].x = 5`, `st.world.cells[3] = 0`. Rebinding the name
--      itself (`world = nil`, `d.w = w`) is not a mutation and is allowed.
--      Locals and loop variables taken from a world expression are tracked
--      as aliases (`local t = world.tanks[1]`, `local cells = w.cells`,
--      `for _, t in ipairs(world.tanks) do`), transitively, so `t.x = 5`
--      is refused too. table.insert / table.remove / table.sort and rawset
--      on a world expression are refused as well.
--
--   5. Reading the wall clock (os.time, os.clock, os.date, love.timer) is
--      refused: the presentation clock is the sim tick (G3_PLAN §7.3).
--
-- Heuristic limits (honest list; the runtime test covers what this cannot):
--   * Aliases are tracked by name across the whole file, without scopes. A
--     name that holds world data in one function and a private table in
--     another is reported in both places (a false positive; rename it).
--   * Aliases made through function calls, return values, table
--     constructors (`local d = { w = world }` then `d.w.x = 1` is caught by
--     the world-name rule, but `local d = { t = world.tanks[1] }` then
--     `d.t.x = 1` is not), varargs, `select` or upvalues set elsewhere are
--     not tracked.
--   * In a multiple assignment only targets directly followed by `=` are
--     seen (`world.a, x = 1, 2` is missed; `x, world.a = 1, 2` is caught).
--   * Calls of other sim mutator functions passed in through a table (for
--     example a function value stored by the app) are not detected; rule 1
--     only stops presentation from obtaining them through require.
--   * Index keys given as strings (`world["tick"] = 1`) are caught (any
--     index counts), but `x["step"](...)` is not detected by rule 3.
-- Comments and the contents of string literals are blanked before rules
-- 2-4 run, so mentions in comments and strings never fire. Rule 1 reads
-- string literals only in a require position.

local M = {}

-- Presentation directories scanned by tools/check_render_purity.lua.
M.DIRS = { "src/render", "src/audio", "src/ui" }

-- src/sim modules presentation may require: contract constants and pure
-- functions that cannot reach world state.
M.SIM_READ_ONLY = {
  units = "unit contract constants",
  terrain = "terrain codes and their read-only property tables",
  geom = "pure integer geometry functions",
  archetypes = "G4 enemy archetype names, codes and constant tables",
  rules = "G5 rules-profile registry (pure resolve function)",
}

-- src/sim modules presentation must not require, with the reason. Anything
-- under src.sim that is not in SIM_READ_ONLY is refused even if missing
-- here; this list documents the classification.
M.SIM_MUTATORS = {
  sim = "sim.new / sim.step mutate the world",
  world = "world.new, world.emit mutate the world",
  move = "move_tank, tank_tick, clear_ice mutate tanks",
  bullets = "try_fire, phase, remove_dead mutate bullets and tanks",
  destruction = "resolve / apply mutate cells and bullets",
  replay = "the replay runner steps the simulation",
  arena = "arena loading and cell-grid construction belong to the app",
  level = "level loading belongs to the app",
  tuning = "tuning tables are owned by the app and the simulation",
  ai = "decide_tank / phase mutate enemies and draw from the sim RNG",
  hq = "resolve consumes bullets and destroys the HQ",
  stage = "init, spawner_phase, remove_dead, outcome_phase mutate the world",
  progress = "G5 progression: pickups, awards, lives, timers and the shovel mutate the world",
  powerups = "G5 power-up placement and effects mutate the world",
  shovel = "G5 Shovel: fortify, expiry and retries rewrite the HQ-enclosure cells",
  campaign = "G5 session and carry belong to the app",
  stun = "G6 friendly-fire stun: marks, applies and clears the stun of player tanks",
}

-- Names that denote the world (or the simulation) in presentation code.
M.WORLD_NAMES = { world = true, sim = true, w = true }

local function line_of(starts, pos)
  local lo, hi = 1, #starts
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if starts[mid] <= pos then
      lo = mid
    else
      hi = mid - 1
    end
  end
  return lo
end

local function line_starts(s)
  local starts = { 1 }
  for pos in s:gmatch("()\n") do
    starts[#starts + 1] = pos + 1
  end
  return starts
end

-- Replaces every character except newlines with a space, so line numbers
-- and column positions stay valid.
local function blank(s)
  return (s:gsub("[^\n]", " "))
end

-- Scans Lua source. Returns two strings of the same length and line layout:
--   keep: comments blanked, string literals kept
--   code: comments blanked, string literal contents blanked (quotes and
--         long-bracket delimiters kept, so `require ""` still looks like a
--         call with a string argument)
function M.scan(source)
  local keep, code = {}, {}
  local i, n = 1, #source
  local function long_bracket(at)
    local eq = source:match("^%[(=*)%[", at)
    if not eq then
      return nil
    end
    local close = "]" .. eq .. "]"
    local open_len = #eq + 2
    local e = source:find(close, at + open_len, true)
    local stop = e and (e + #close - 1) or n
    return stop, open_len, e and #close or 0
  end
  while i <= n do
    local c = source:sub(i, i)
    if c == "-" and source:sub(i + 1, i + 1) == "-" then
      local stop = long_bracket(i + 2)
      if not stop then
        stop = (source:find("\n", i, true) or (n + 1)) - 1
      end
      local text = blank(source:sub(i, stop))
      keep[#keep + 1], code[#code + 1] = text, text
      i = stop + 1
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= n do
        local d = source:sub(j, j)
        if d == "\\" and source:sub(j + 1, j + 1) == "z" then
          j = source:find("[^%s]", j + 2) or (n + 1)
        elseif d == "\\" then
          j = j + 2
        elseif d == c or d == "\n" then
          break
        else
          j = j + 1
        end
      end
      local stop = math.min(j, n)
      local text = source:sub(i, stop)
      keep[#keep + 1] = text
      if stop > i and source:sub(stop, stop) == c then
        code[#code + 1] = c .. blank(source:sub(i + 1, stop - 1)) .. c
      else
        code[#code + 1] = c .. blank(source:sub(i + 1, stop))
      end
      i = stop + 1
    elseif c == "[" and source:match("^%[=*%[", i) then
      local stop, open_len, close_len = long_bracket(i)
      local text = source:sub(i, stop)
      keep[#keep + 1] = text
      code[#code + 1] = source:sub(i, i + open_len - 1)
        .. blank(source:sub(i + open_len, stop - close_len))
        .. source:sub(stop - close_len + 1, stop)
      i = stop + 1
    else
      local j = source:find("[%-\"'%[]", i) or (n + 1)
      if j == i then
        j = i + 1
      end
      local text = source:sub(i, j - 1)
      keep[#keep + 1], code[#code + 1] = text, text
      i = j
    end
  end
  return table.concat(keep), table.concat(code)
end

-- Skips a balanced (...) or [...] group starting at `pos` (the opener).
-- Returns the position after the closer, or nil when unbalanced.
local function skip_group(code, pos)
  local open = code:sub(pos, pos)
  local close = open == "(" and ")" or "]"
  local depth = 0
  for k = pos, #code do
    local ch = code:sub(k, k)
    if ch == open then
      depth = depth + 1
    elseif ch == close then
      depth = depth - 1
      if depth == 0 then
        return k + 1
      end
    end
  end
  return nil
end

-- Parses a prefix-expression chain that starts with the identifier at
-- `pos`: Name { .Name | [exp] | :Name(args) | (args) | "str" | {..} }.
-- Returns { names = { root, field... }, last = "name"|"field"|"index"|"call",
-- stop = position after the chain }.
local function chain_at(code, pos)
  local root, p = code:match("^([%a_][%w_]*)()", pos)
  local chain = { names = { root }, last = "name", stop = p, world_at = nil }
  while true do
    local q = code:match("^%s*()", p)
    local ch = code:sub(q, q)
    if ch == "." and code:sub(q + 1, q + 1) ~= "." then
      local name, after = code:match("^%.%s*([%a_][%w_]*)()", q)
      if not name then
        break
      end
      chain.names[#chain.names + 1] = name
      chain.last, p = "field", after
    elseif ch == "[" and not code:match("^%[=*%[", q) then
      local after = skip_group(code, q)
      if not after then
        break
      end
      chain.last, p = "index", after
    elseif ch == ":" and code:sub(q + 1, q + 1) ~= ":" then
      local name, after = code:match("^:%s*([%a_][%w_]*)%s*()", q)
      if not name or code:sub(after, after) ~= "(" then
        break
      end
      chain.names[#chain.names + 1] = name
      after = skip_group(code, after)
      if not after then
        break
      end
      chain.last, p = "call", after
    elseif ch == "(" then
      local after = skip_group(code, q)
      if not after then
        break
      end
      chain.last, p = "call", after
    else
      break
    end
    chain.stop = p
  end
  return chain
end

-- True when the chain names world state: its root is a world name or an
-- alias, or a later segment is a world name.
local function touches_world(chain, aliases)
  local root = chain.names[1]
  if M.WORLD_NAMES[root] or aliases[root] then
    return true
  end
  for k = 2, #chain.names do
    if M.WORLD_NAMES[chain.names[k]] then
      return true
    end
  end
  return false
end

-- True when the chain indexes into world state (and does not just name it):
-- some access follows the root alias or a world-name segment.
local function indexes_world(chain, aliases)
  if chain.last ~= "field" and chain.last ~= "index" then
    return false
  end
  local root = chain.names[1]
  if M.WORLD_NAMES[root] or aliases[root] then
    -- `world.x = ...` or `world[1] = ...`: the chain ends in an access.
    return true
  end
  -- A world-name segment that is not the last name, or the last name
  -- followed by an index: `st.world.x`, `st.world[1]`.
  for k = 2, #chain.names do
    if M.WORLD_NAMES[chain.names[k]] and (k < #chain.names or chain.last == "index") then
      return true
    end
  end
  return false
end

-- Identifier occurrences that start a chain (not preceded by `.` or `:`,
-- and not keywords). Calls fn(pos, name).
local KEYWORDS = {}
local KEYWORD_LIST = "and break do else elseif end false for function goto if in local nil not or"
  .. " repeat return then true until while"
for kw in KEYWORD_LIST:gmatch("%a+") do
  KEYWORDS[kw] = true
end

-- The last non-space character before `pos` and its position.
local function prev_char(code, pos)
  local k = pos - 1
  while k >= 1 and code:sub(k, k):match("%s") do
    k = k - 1
  end
  return code:sub(k, k), k
end

-- True when the identifier at `pos` is a field or method name (`x.name`,
-- `x:name`), not the start of an expression. `..name` is a concatenation.
local function is_member(code, pos)
  local ch, k = prev_char(code, pos)
  if ch == "." then
    return code:sub(k - 1, k - 1) ~= "."
  end
  return ch == ":" and code:sub(k - 1, k - 1) ~= ":"
end

local function each_chain_start(code, fn)
  for pos, name in code:gmatch("()%f[%w_]([%a_][%w_]*)") do
    if not KEYWORDS[name] and not is_member(code, pos) then
      fn(pos, name)
    end
  end
end

-- Splits a comma-separated expression list at top level (outside brackets).
local function split_top(s)
  local parts, depth, start = {}, 0, 1
  for k = 1, #s do
    local ch = s:sub(k, k)
    if ch == "(" or ch == "[" or ch == "{" then
      depth = depth + 1
    elseif ch == ")" or ch == "]" or ch == "}" then
      depth = depth - 1
    elseif ch == "," and depth == 0 then
      parts[#parts + 1] = s:sub(start, k - 1)
      start = k + 1
    end
  end
  parts[#parts + 1] = s:sub(start)
  return parts
end

local function expr_touches_world(expr, aliases)
  local first = expr:match("^%s*()[%a_]")
  if not first then
    return false
  end
  local name = expr:match("^[%a_][%w_]*", first)
  if KEYWORDS[name] then
    return false
  end
  return touches_world(chain_at(expr, first), aliases)
end

-- Collects alias names (locals and loop variables bound to world
-- expressions), iterating to a fixed point so aliases of aliases count.
local function collect_aliases(code)
  local aliases = {}
  local changed = true
  while changed do
    changed = false
    local function mark(name)
      if not aliases[name] and not M.WORLD_NAMES[name] then
        aliases[name] = true
        changed = true
      end
    end
    for names, rhs in code:gmatch("local%s+([%a_][%w_ \t,]-)%s*=%s*([^\n]+)") do
      local exprs = split_top(rhs)
      local k = 1
      for name in names:gmatch("[%a_][%w_]*") do
        if exprs[k] and expr_touches_world(exprs[k], aliases) then
          mark(name)
        end
        k = k + 1
      end
    end
    for names, iter in code:gmatch("for%s+([%a_][%w_ \t,]-)%s+in%s+(.-)%s+do%f[^%w_]") do
      local inner = iter:match("^[%a_][%w_%.]*%s*%((.*)%)%s*$") or iter
      if expr_touches_world(inner, aliases) then
        for name in names:gmatch("[%a_][%w_]*") do
          mark(name)
        end
      end
    end
  end
  return aliases
end

local function sim_module(name)
  local norm = name:gsub("/", ".")
  if norm == "src.sim" then
    return ""
  end
  return norm:match("^src%.sim%.(.+)$")
end

-- Returns a list of problem messages ("path:line: message") for one file.
function M.check_source(path, source)
  local problems = {}
  local keep, code = M.scan(source)
  local starts = line_starts(code)
  local function report(pos, msg)
    problems[#problems + 1] =
      { pos = pos, text = ("%s:%d: %s"):format(path, line_of(starts, pos), msg) }
  end

  -- Rules 1 and 2: requires.
  for pos in code:gmatch("()%f[%w_]require%f[^%w_]") do
    if not is_member(code, pos) then
      local rest = keep:sub(pos + #"require")
      local name = rest:match('^%s*%(?%s*"([^"\n]*)"')
        or rest:match("^%s*%(?%s*'([^'\n]*)'")
        or rest:match("^%s*%(?%s*%[=*%[(.-)%]=*%]")
      if not name then
        report(pos, "require with a non-literal module name (cannot be checked)")
      else
        local mod = sim_module(name)
        if mod and not M.SIM_READ_ONLY[mod] then
          local why = M.SIM_MUTATORS[mod] or "not classified as a read-only sim helper"
          report(pos, ("requires simulation module %s (%s)"):format(name, why))
        end
      end
    end
  end
  for pos, field in code:gmatch("()%f[%w_]package%s*%.%s*([%a_][%w_]*)") do
    if field == "loaded" or field == "preload" then
      report(pos, "uses package." .. field .. " (bypasses the require check)")
    end
  end
  for pos in code:gmatch("()%f[%w_]package%s*%[") do
    report(pos, "indexes `package` (bypasses the require check)")
  end

  -- Rule 5 (G3 R2, G3_PLAN §7.3): the presentation clock is the sim tick
  -- only. Reading the wall clock (os.time, os.clock, os.date, love.timer)
  -- in presentation code is refused; frame statistics reach the debug
  -- overlay as values from src/app.
  for pos, field in code:gmatch("()%f[%w_]os%s*%.%s*([%a_][%w_]*)") do
    if field == "time" or field == "clock" or field == "date" then
      report(pos, "reads the wall clock (os." .. field .. "); animation time is the sim tick")
    end
  end
  for pos in code:gmatch("()%f[%w_]love%s*%.%s*timer%f[^%w_]") do
    report(pos, "uses love.timer; animation time is the sim tick")
  end

  -- Rule 3: calls of a field named step.
  for pos in code:gmatch("()%f[%w_]step%f[^%w_]") do
    local rest = code:sub(pos + 4)
    local called = rest:match("^%s*[%(\"'{]") or rest:match("^%s*%[=*%[")
    if called and is_member(code, pos) then
      report(pos, "calls a `step` function (sim.step is the simulation mutator)")
    end
  end

  -- Rule 4: assignments into world state and table mutators.
  local aliases = collect_aliases(code)
  each_chain_start(code, function(pos, name)
    if name == "table" or name == "rawset" then
      local fn, args = code:match("^table%s*%.%s*([%a_]+)%s*()%(", pos)
      if name == "rawset" then
        fn, args = "rawset", code:match("^rawset%s*()%(", pos)
      end
      if args and (fn == "insert" or fn == "remove" or fn == "sort" or fn == "rawset") then
        local stop = skip_group(code, args) or (#code + 1)
        local first = split_top(code:sub(args + 1, stop - 2))[1]
        if expr_touches_world(first, aliases) then
          report(pos, ("%s on world state"):format(fn == "rawset" and "rawset" or "table." .. fn))
        end
      end
      return
    end
    local chain = chain_at(code, pos)
    local after = code:match("^%s*()", chain.stop)
    local is_assign = code:sub(after, after) == "=" and code:sub(after + 1, after + 1) ~= "="
    if is_assign and indexes_world(chain, aliases) then
      report(pos, ("assigns into world state (%s...)"):format(table.concat(chain.names, ".")))
    end
  end)

  table.sort(problems, function(a, b)
    return a.pos < b.pos
  end)
  local out = {}
  for k, p in ipairs(problems) do
    out[k] = p.text
  end
  return out
end

return M
