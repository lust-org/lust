-- Tokenizing: the token tables of a whole file.
local clang = require "lust.clang"
local src = dofile(arg[0]:gsub("[^/]*$", "") .. "_source.lua")(30)
local tu = assert(clang.parse("/bench/main.c", nil, { unsaved = { ["/bench/main.c"] = src } }))

local n = 0
for _ = 1, 10 do
  local toks = tu:tokens()
  for i = 1, #toks do
    local t = toks[i]
    n = n + #t.text + #t.kind + t.line
  end
end
-- The result, so the work can neither be skipped nor silently go wrong.
assert(n == 3264120, n)
