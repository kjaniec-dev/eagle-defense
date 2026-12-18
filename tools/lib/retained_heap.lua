-- Finalizers and LuaJIT's string table can release memory on later cycles.
-- Count only after consecutive full collections report the same size.
local M = {}

function M.measure()
  local heap
  for _ = 1, 64 do
    local previous = heap
    collectgarbage("collect")
    heap = collectgarbage("count")
    if heap == previous then
      return heap
    end
  end
  error(("Lua heap did not settle after 64 full collections (%.2f KiB)"):format(heap))
end

return M
