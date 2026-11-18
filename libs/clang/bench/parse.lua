-- Parsing: mostly libclang's own work, the binding's share is the
-- argument and unsaved file handling and the tu object.
local clang = require "lust.clang"
local src = dofile(arg[0]:gsub("[^/]*$", "") .. "_source.lua")(30)

local n = 0
for _ = 1, 3 do
  local tu = assert(clang.parse("/bench/main.c", { "-std=c11", "-Wall" },
    { unsaved = { ["/bench/main.c"] = src } }))
  n = n + #tu:cursor():children() + #tu:diagnostics()
  tu:close()
end
-- The result, so the work can neither be skipped nor silently go wrong.
assert(n == 360, n) -- (90 declarations, 30 unused function warnings)
