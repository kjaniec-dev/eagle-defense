-- Data-only v1 local profile, independent of the filesystem and LÖVE.
local serialize = require("src.core.serialize")
local settings = require("src.app.settings")
local M = { LIMIT = 64 * 1024, SEQUENCE_MAX = 2 ^ 53 - 1 }
local integer = settings.integer

local function fields(value, names)
  if type(value) ~= "table" then
    return false
  end
  local count = 0
  for key in pairs(value) do
    if not names[key] then
      return false
    end
    count = count + 1
  end
  local expected = 0
  for _ in pairs(names) do
    expected = expected + 1
  end
  return count == expected
end

local function before(a, b)
  return a.score > b.score or a.score == b.score and a.order < b.order
end

function M.new(catalog, score_max, digest)
  local model = {}
  local stages = {}
  for _, stage in ipairs(catalog.stages) do
    stages[stage] = true
  end

  function model.defaults()
    return {
      campaign = catalog.version,
      settings = settings.defaults(),
      progress = {
        { highest_stage = 1, completed = false },
        { highest_stage = 1, completed = false },
      },
      scores = { {}, {} },
    }
  end

  function model.validate(value, sequence)
    if
      not fields(value, { campaign = true, settings = true, progress = true, scores = true })
      or value.campaign ~= catalog.version
      or not settings.validate(value.settings)
      or not settings.array(value.progress, 2, 2)
      or not settings.array(value.scores, 2, 2)
    then
      return false
    end
    for mode, progress in ipairs(value.progress) do
      if
        not fields(progress, { highest_stage = true, completed = true })
        or type(progress.completed) ~= "boolean"
        or not stages[progress.highest_stage]
        or progress.completed and progress.highest_stage ~= catalog.target
      then
        return false
      end
      local board, seen = value.scores[mode], {}
      if not settings.array(board, 0, 10) then
        return false
      end
      for i, row in ipairs(board) do
        if
          not fields(row, { score = true, stage = true, completed = true, order = true })
          or not integer(row.score, 0, mode * score_max)
          or not stages[row.stage]
          or type(row.completed) ~= "boolean"
          or row.completed and row.stage ~= catalog.target
          or not integer(row.order, 1, sequence)
          or seen[row.order]
          or i > 1 and not before(board[i - 1], row)
        then
          return false
        end
        seen[row.order] = true
      end
    end
    return true
  end

  local function checksum(envelope)
    return digest(serialize.encode({
      schema = envelope.schema,
      sequence = envelope.sequence,
      payload = envelope.payload,
    }))
  end

  function model.encode(value, sequence)
    assert(integer(sequence, 1, M.SEQUENCE_MAX) and model.validate(value, sequence))
    local envelope = { schema = 1, sequence = sequence, payload = value }
    envelope.checksum = checksum(envelope)
    local bytes = serialize.encode(envelope)
    assert(#bytes <= M.LIMIT, "Profile exceeds slot limit")
    return bytes
  end

  function model.decode(bytes)
    local value = serialize.decode(bytes, { max_bytes = M.LIMIT })
    if
      not fields(value, { schema = true, sequence = true, payload = true, checksum = true })
      or not integer(value.schema, 1, M.SEQUENCE_MAX)
      or not integer(value.sequence, 1, M.SEQUENCE_MAX)
      or type(value.payload) ~= "table"
      or type(value.checksum) ~= "string"
      or #value.checksum ~= 64
      or not value.checksum:match("^[0-9a-f]+$")
      or value.checksum ~= checksum(value)
    then
      return nil, "invalid"
    end
    if value.schema ~= 1 then
      return value, "future"
    end
    if
      integer(value.payload.campaign, 1, M.SEQUENCE_MAX)
      and value.payload.campaign ~= catalog.version
    then
      local payload = model.defaults()
      if settings.validate(value.payload.settings) then
        payload.settings = value.payload.settings
      end
      value.payload = payload
      return value, "other campaign"
    end
    if not model.validate(value.payload, value.sequence) then
      return nil, "invalid"
    end
    return value, "ok"
  end

  function model.install(value, mode, stage)
    local progress = value.progress[mode]
    if stage <= progress.highest_stage then
      return false
    end
    progress.highest_stage = stage
    return true
  end

  function model.finish(value, sequence, mode, stage, completed, score)
    local progress = value.progress[mode]
    local changed = completed and not progress.completed
    if completed then
      progress.completed = true
    end
    if score == nil then
      return changed
    end
    local board = value.scores[mode]
    local entry = { score = score, stage = stage, completed = completed, order = sequence }
    for i = 1, math.min(10, #board + 1) do
      if not board[i] or before(entry, board[i]) then
        table.insert(board, i, entry)
        board[11] = nil
        return true, i
      end
    end
    return changed
  end

  return model
end

return M
