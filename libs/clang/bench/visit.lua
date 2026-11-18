-- Walking the whole AST with visit, looking at kinds and names: the
-- per-cursor cost of the binding (callbacks, cursor objects, strings).
local clang = require "lust.clang"
local src = dofile(arg[0]:gsub("[^/]*$", "") .. "_source.lua")(30)
local tu = assert(clang.parse("/bench/main.c", nil, { unsaved = { ["/bench/main.c"] = src } }))
local root = tu:cursor()

local n = 0
for _ = 1, 20 do
  root:visit(function(c, parent)
    local kind = c:kind()
    if kind == "FieldDecl" or kind == "ParmDecl" or kind == "EnumConstantDecl" then
      n = n + #c:name() + #parent:name()
    end
    return "recurse"
  end)
end
-- The result, so the work can neither be skipped nor silently go wrong.
assert(n == 34860, n)
