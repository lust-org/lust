-- lust.clang: a small C-to-C code generator. For every struct of a header
-- it prints its layout (offsets and sizes, from the compiler, not guessed)
-- and generates a C function that prints a value of it.
--
--   build/src/lust examples/clang.lua [header.h [clang args...]]
--
-- lust.clang is not linked into `lust` (libclang is a dynamic dependency),
-- `lust` loads it from where it is installed; uninstalled, point it to
-- the build: LUA_CPATH='build/libs/?.so;;' build/src/lust examples/clang.lua
--
-- Without arguments it uses a header of its own, parsed from memory.

local clang = require "lust.clang"

local file = arg[1] or "/example/point.h"
local args = { "-x", "c", "-std=c11" }
for i = 2, #arg do args[#args + 1] = arg[i] end

local opts = {}
if not arg[1] then
  opts.unsaved = { [file] = [[
#include <stdint.h>

/** A point in the plane. */
struct point {
  int32_t x; /**< horizontal */
  int32_t y; /**< vertical */
  const char *label;
  unsigned visible : 1;
};

enum shape_kind { SHAPE_LINE, SHAPE_POLY = 4 };

/** A shape: some points. */
struct shape {
  enum shape_kind kind;
  struct point pts[4];
  double scale;
};
]] }
end

local tu, err = clang.parse(file, args, opts)
if not tu then
  io.stderr:write(err, "\n")
  os.exit(1)
end
-- Errors in the source don't fail the parse, they are diagnostics.
for _, d in ipairs(tu:diagnostics()) do io.stderr:write(d.text, "\n") end

-- The printf format and argument for a field of type ty (nil: not
-- printable by itself).
local function format(ty, expr)
  local kind = ty:canonical():kind()
  if kind == "Pointer" and ty:pointee():canonical():kind():match("^Char") then
    return "%s", expr
  elseif kind:match("^U") or kind == "Bool" then
    return "%llu", "(unsigned long long)" .. expr
  elseif kind:match("Int$") or kind:match("^Long") or kind:match("Short$")
    or kind:match("^Char") or kind == "Enum" then
    return "%lld", "(long long)" .. expr
  elseif kind == "Float" or kind == "Double" then
    return "%g", expr
  end
end

local out = {}
local function emit(...) out[#out + 1] = string.format(...) end

for _, decl in ipairs(tu:cursor():children()) do
  -- Only what the header itself defines, not what it includes.
  if decl:kind() == "StructDecl" and decl:isdefinition() and decl:ismainfile() then
    local name, ty = decl:name(), decl:type()
    print(string.format("struct %s: %d bytes, aligned to %d%s", name, ty:size(), ty:align(),
      decl:brief() and (" -- " .. decl:brief()) or ""))
    emit("void print_%s(const struct %s *v) {\n", name, name)
    emit('  printf("struct %s {");\n', name)
    for _, field in ipairs(ty:fields()) do
      local fty, fname = field:type(), field:name()
      local bits = field:isbitfield() and string.format(" : %d", field:bitwidth()) or ""
      print(string.format("  %-24s %-12s bit %3d%s", fty:name(), fname .. bits,
        field:offset(), field:brief() and ("  -- " .. field:brief()) or ""))
      local fmt, value = format(fty, "v->" .. fname)
      if fmt then
        emit('  printf(" .%s = %s,", %s);\n', fname, fmt, value)
      elseif fty:canonical():kind() == "Record" then
        -- a nested struct: its own print function
        emit('  printf(" .%s = ");\n  print_%s(&v->%s);\n', fname,
          fty:canonical():declaration():name(), fname)
      else
        emit('  printf(" .%s = ...,");\n', fname)
      end
    end
    emit('  printf(" }\\n");\n}\n\n')
  elseif decl:kind() == "EnumDecl" and decl:ismainfile() then
    local values = {}
    for _, c in ipairs(decl:children()) do values[#values + 1] = c:name() .. "=" .. c:value() end
    print(string.format("enum %s: %s", decl:name(), table.concat(values, ", ")))
  end
end

print("\n-- generated:\n")
io.write(table.concat(out))
