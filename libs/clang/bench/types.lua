-- What a struct dumper does: records, their fields with types, offsets
-- and sizes, enum values and doc comments.
local clang = require "lust.clang"
local src = dofile(arg[0]:gsub("[^/]*$", "") .. "_source.lua")(30)
local tu = assert(clang.parse("/bench/main.c", nil, { unsaved = { ["/bench/main.c"] = src } }))
local decls = tu:cursor():children()

local n = 0
for _ = 1, 20 do
  for i = 1, #decls do
    local d = decls[i]
    local kind = d:kind()
    if kind == "StructDecl" then
      local ty = d:type()
      n = n + ty:size() + ty:align() + #d:brief()
      local fields = ty:fields()
      for j = 1, #fields do
        local f = fields[j]
        local fty = f:type()
        n = n + f:offset() + #f:name() + #fty:name() + #fty:canonical():kind()
        if f:isbitfield() then n = n + f:bitwidth() end
      end
    elseif kind == "EnumDecl" then
      local consts = d:children()
      for j = 1, #consts do n = n + consts[j]:value() end
    end
  end
end
-- The result, so the work can neither be skipped nor silently go wrong.
assert(n == 1685460, n)
