local T = require "t"
local clang = require "lust.clang"

-- Sources are parsed from memory (unsaved files), under a directory that
-- does not exist: nothing depends on the files of the machine, except for
-- clang's own headers (<stddef.h>).
local MAIN = "/lust-test/main.c"

local SRC = [[
#include <stddef.h>
#include "inc.h"

/** A point. */
struct point {
  int x; /**< the x */
  int y;
  unsigned flags : 3;
  struct { int a; } inner;
};

typedef struct point point_t;

enum color { RED, GREEN = 5, BLUE };
enum big { HUGE = 0xffffffffu };

#define ANSWER 42
#define MAX(a, b) ((a) > (b) ? (a) : (b))

/**
 * Adds two numbers.
 * \param a the first
 * \param[in] b the second
 * \return the sum
 */
static inline int add(int a, int b) { return a + b; }

extern int logf_(const char *fmt, ...);
const int k = 3 * 4;
const char *s = "str";
#if 0
skipped
#endif
size_t z;
union u { int i; double d; };
int arr[10];
int neg = -1;
volatile int *restrict vp;
]]

local INC = "int from_inc;\n"

local function parse(src, opts, args)
  opts = opts or {}
  opts.unsaved = { [MAIN] = src or SRC, ["/lust-test/inc.h"] = INC }
  return clang.parse(MAIN, args, opts)
end

-- The top-level cursor of the main file named name (of kind kind).
local function find(tu, name, kind)
  for _, c in ipairs(tu:cursor():children()) do
    if c:name() == name and (kind == nil or c:kind() == kind) and c:ismainfile() then
      return c
    end
  end
  error("no " .. name)
end

-- The first cursor below c (depth first) of the given kind.
local function first(c, kind)
  local found
  c:visit(function(x)
    if x:kind() == kind then
      found = x
      return "break"
    end
    return "recurse"
  end)
  return found
end

local function names(list)
  local t = {}
  for i, c in ipairs(list) do t[i] = c:name() end
  return table.concat(t, ",")
end

-- A big source: n structs with a few fields each.
local function big_source(n)
  local t = {}
  for i = 1, n do
    t[#t + 1] = string.format("struct s%d { int a%d; char *b; double c[%d]; };", i, i, i)
  end
  return table.concat(t, "\n") .. "\n"
end

T.run {
  parse_without_errors = function()
    local tu = assert(parse())
    local diags = tu:diagnostics()
    T.eq(#diags, 0, diags[1] and diags[1].text)
    T.eq(tu:cursor():kind(), "TranslationUnit")
  end,

  -- libclang finds its own headers (<stddef.h>; see resource_dir in
  -- clang.c). (Whether a -resource-dir of the caller wins can't be told
  -- everywhere: Debian's libclang finds them without one, too.)
  resource_dir = function()
    local tu = assert(parse("#include <stddef.h>\nsize_t n;\n"))
    T.eq(#tu:diagnostics(), 0)
  end,

  diagnostics = function()
    local tu = assert(parse("int f(void) { return x; }\n#warning hey\n"))
    local d = tu:diagnostics()
    T.eq(#d, 2)
    T.eq(d[1].severity, "error")
    T.eq(d[1].message, "use of undeclared identifier 'x'")
    T.eq(d[1].file, MAIN)
    T.eq(d[1].line, 1)
    T.eq(d[1].column, 22)
    T.eq(d[1].category, "Semantic Issue")
    assert(d[1].text:find("main.c:1:22: error: use of undeclared identifier 'x'", 1, true),
      d[1].text)
    T.eq(d[2].severity, "warning")
    T.eq(d[2].option, "-W#warnings")
  end,

  missing_file_returns_nil = function()
    local tu, err = clang.parse("/lust-test/nope.c")
    T.eq(tu, nil)
    T.eq(err, "cannot parse '/lust-test/nope.c'")
  end,

  misuse_raises = function()
    T.raises(function() clang.parse() end, "bad argument #1")
    T.raises(function() clang.parse(MAIN, "-I") end, "bad argument #2")
    T.raises(function() clang.parse(MAIN, { "-I", 1 }) end, "args[2] must be a string")
    T.raises(function() clang.parse(MAIN, nil, { nope = true }) end, "unknown option 'nope'")
    T.raises(function() clang.parse(MAIN, nil, { keep_going = 1 }) end,
      "keep_going must be a boolean")
    T.raises(function() clang.parse(MAIN, nil, { unsaved = "x" }) end,
      "unsaved must be a table")
    T.raises(function() clang.parse(MAIN, nil, { unsaved = { [MAIN] = 1 } }) end,
      "unsaved must map file names to strings")
    local tu = assert(parse())
    T.raises(function() tu.cursor() end, "bad argument #1")
    T.raises(function() tu:cursor():visit() end, "bad argument #1")
    T.raises(function() tu:cursor():location("nope") end, "invalid option 'nope'")
  end,

  struct_fields_and_layout = function()
    local tu = assert(parse())
    local point = find(tu, "point", "StructDecl")
    T.eq(tostring(point), "StructDecl point")
    assert(point:isdefinition())
    local ty = point:type()
    T.eq(ty:kind(), "Record")
    T.eq(ty:name(), "struct point")
    T.eq(tostring(ty), "struct point")
    T.eq(ty:size(), 16)
    T.eq(ty:align(), 4)
    T.eq(ty:offsetof("y"), 32)
    local v, err = ty:offsetof("nope")
    T.eq(v, nil)
    T.eq(err, "no field 'nope'")
    local fields = ty:fields()
    T.eq(names(fields), "x,y,flags,inner")
    T.eq(fields[2]:offset(), 32)
    T.eq(fields[1]:type():kind(), "Int")
    assert(fields[3]:isbitfield())
    T.eq(fields[3]:bitwidth(), 3)
    T.eq(fields[1]:bitwidth(), nil)
    T.eq(fields[1]:parent(), point)
    -- an anonymous struct
    local inner = fields[4]:type()
    assert(inner:declaration():isanonymous())
    T.eq(names(inner:fields()), "a")
    T.eq(names(point:children()), "x,y,flags,,inner")
    -- not a record
    T.eq(fields[1]:type():fields(), nil)
    -- an incomplete type
    local tu2 = assert(parse("struct fwd; struct fwd *p;\n"))
    local fwd = find(tu2, "p"):type():pointee()
    v, err = fwd:size()
    T.eq(v, nil)
    T.eq(err, "incomplete type")
  end,

  typedefs_and_types = function()
    local tu = assert(parse())
    local td = find(tu, "point_t", "TypedefDecl")
    T.eq(td:underlying():name(), "struct point")
    T.eq(td:type():kind(), "Typedef")
    T.eq(td:type():typedefname(), "point_t")
    T.eq(td:type():canonical():name(), "struct point")
    T.eq(td:type():canonical(), find(tu, "point"):type():canonical())
    T.eq(find(tu, "k"):type():typedefname(), nil)
    local arr = find(tu, "arr"):type()
    T.eq(arr:kind(), "ConstantArray")
    T.eq(arr:count(), 10)
    T.eq(arr:element():name(), "int")
    T.eq(arr:size(), 40)
    local s = find(tu, "s"):type()
    T.eq(s:kind(), "Pointer")
    assert(s:pointee():isconst())
    assert(not s:isconst())
    T.eq(s:pointee():unqualified():name(), "char")
    local vp = find(tu, "vp"):type()
    assert(vp:isrestrict())
    assert(vp:pointee():isvolatile())
    local z = find(tu, "z"):type()
    T.eq(z:typedefname(), "size_t")
    T.eq(z:canonical():kind(), "ULong")
    T.eq(z:declaration():kind(), "TypedefDecl")
    local u = find(tu, "u", "UnionDecl"):type()
    T.eq(u:size(), 8)
    T.eq(u:fields()[2]:offset(), 0)
    -- (an elaborated type, "struct point", names the record)
    -- (older versions; newer ones drop that sugar in C)
    local elaborated = find(tu, "point_t"):underlying()
    if elaborated:kind() == "Elaborated" then
      T.eq(elaborated:named():kind(), "Record")
    else
      T.eq(elaborated:kind(), "Record")
    end
  end,

  enums = function()
    local tu = assert(parse())
    local color = find(tu, "color", "EnumDecl")
    T.eq(color:integertype():name(), "unsigned int")
    local consts = color:children()
    T.eq(names(consts), "RED,GREEN,BLUE")
    T.eq(consts[1]:value(), 0)
    T.eq(consts[2]:value(), 5)
    T.eq(consts[3]:value(), 6)
    T.eq(consts[3]:kind(), "EnumConstantDecl")
    T.eq(find(tu, "big"):children()[1]:value(), 4294967295)
    T.eq(color:value(), nil)
  end,

  functions = function()
    local tu = assert(parse())
    local add = find(tu, "add", "FunctionDecl")
    T.eq(names(add:args()), "a,b")
    T.eq(add:result():name(), "int")
    T.eq(add:storage(), "static")
    T.eq(add:linkage(), "internal")
    assert(add:isinline())
    assert(not add:isvariadic())
    local ft = add:type()
    T.eq(ft:kind(), "FunctionProto")
    T.eq(ft:result():kind(), "Int")
    T.eq(#ft:args(), 2)
    T.eq(ft:args()[2]:name(), "int")
    local logf = find(tu, "logf_")
    assert(logf:isvariadic())
    assert(logf:type():isvariadic())
    T.eq(logf:storage(), "extern")
    T.eq(logf:linkage(), "external")
    assert(not logf:isdefinition())
    T.eq(logf:definition(), nil)
    T.eq(logf:usr(), "c:@F@logf_")
    T.eq(find(tu, "k"):args(), nil)
    T.eq(find(tu, "k"):type():args(), nil)
    -- operators in the body
    local op = first(add, "BinaryOperator")
    T.eq(op:operator(), "+")
    local neg = first(find(tu, "neg"), "UnaryOperator")
    local spelling, fix = neg:operator()
    T.eq(spelling, "-")
    T.eq(fix, "prefix")
    T.eq(add:operator(), nil)
    -- references
    local ref = first(add, "DeclRefExpr")
    T.eq(ref:referenced(), add:args()[1])
    T.eq(ref:referenced():lexicalparent(), add)
  end,

  comments = function()
    local tu = assert(parse())
    local point = find(tu, "point")
    T.eq(point:comment(), "/** A point. */")
    T.eq(point:brief(), "A point.")
    T.eq(point:type():fields()[1]:brief(), "the x")
    T.eq(point:type():fields()[2]:comment(), nil)
    local add = find(tu, "add")
    T.eq(add:brief(), "Adds two numbers.")
    local doc = add:doc()
    T.eq(doc.kind, "FullComment")
    local params, ret = {}, nil
    for _, c in ipairs(doc.children) do
      if c.kind == "ParamCommand" then params[#params + 1] = c end
      if c.kind == "BlockCommand" then ret = c end
    end
    T.eq(#params, 2)
    T.eq(params[1].param, "a")
    T.eq(params[1].index, 1)
    T.eq(params[1].direction, nil)
    T.eq(params[2].direction, "in")
    T.eq(params[2].index, 2)
    T.eq(ret.name, "return")
    local para = ret.children[1]
    T.eq(para.kind, "Paragraph")
    T.eq(para.children[1].text, " the sum")
    T.eq(find(tu, "z"):doc(), nil)
    -- all comments, not only doc comments
    tu = assert(parse("// plain\nint x;\n", nil, { "-fparse-all-comments" }))
    T.eq(find(tu, "x"):comment(), "// plain")
  end,

  evaluate = function()
    local tu = assert(parse())
    T.eq(find(tu, "k"):evaluate(), 12)
    T.eq(find(tu, "s"):evaluate(), "str")
    T.eq(find(tu, "neg"):evaluate(), -1)
    T.eq(find(tu, "point"):evaluate(), nil)
  end,

  macros = function()
    local tu = assert(parse(nil, { detailed_preprocessing = true }))
    local answer = find(tu, "ANSWER", "MacroDefinition")
    assert(not answer:isfunctionlike())
    local toks = answer:tokens()
    T.eq(#toks, 2)
    T.eq(toks[2].text, "42")
    T.eq(toks[2].kind, "literal")
    assert(find(tu, "MAX"):isfunctionlike())
    -- predefined macros have no location
    local predefined
    for _, c in ipairs(tu:cursor():children()) do
      if c:name() == "__clang__" then predefined = c end
    end
    T.eq(predefined:kind(), "MacroDefinition")
    T.eq(predefined:location(), nil)
    T.eq(predefined:range(), nil)
    local inc = find(tu, "inc.h", "InclusionDirective")
    T.eq(inc:includedfile(), "/lust-test/inc.h")
    T.eq(find(tu, "stddef.h"):includedfile():match("stddef%.h$"), "stddef.h")
    T.eq(find(tu, "point"):includedfile(), nil)
    -- without detailed_preprocessing there are none
    for _, c in ipairs(assert(parse()):cursor():children()) do
      assert(c:kind() ~= "MacroDefinition")
    end
  end,

  locations_and_ranges = function()
    local tu = assert(parse())
    local src = tu:source()
    T.eq(src, SRC)
    local point = find(tu, "point")
    local file, line, column, pos = point:location()
    T.eq(file, MAIN)
    T.eq(line, 5)
    T.eq(column, 8)
    T.eq(src:sub(pos, pos + 4), "point")
    local f, start, stop = point:range()
    T.eq(f, MAIN)
    T.eq(src:sub(start, stop):match("^struct point {.*}$") ~= nil, true)
    T.eq(src:sub(stop + 1, stop + 1), ";")
    assert(point:ismainfile())
    assert(not point:issystemheader())
    local from_inc
    for _, c in ipairs(tu:cursor():children()) do
      if c:name() == "from_inc" then from_inc = c end
      if c:name() == "size_t" then assert(c:issystemheader()) end
    end
    assert(not from_inc:ismainfile())
    T.eq((from_inc:location()), "/lust-test/inc.h")
    T.eq(tu:source("/lust-test/inc.h"), INC)
    local v, err = tu:source("/lust-test/nope.h")
    T.eq(v, nil)
    T.eq(err, "no file '/lust-test/nope.h' in the translation unit")
    -- spelling location: inside the macro definition (libclang 18 gives
    -- the expansion location there, too)
    tu = assert(parse("#define DECL int m;\nDECL\n"))
    local m = find(tu, "m")
    assert(m:ismainfile())
    T.eq(select(2, m:location()), 2)
    local spelling = select(2, m:location("spelling"))
    assert(spelling == 1 or spelling == 2, spelling)
  end,

  tokens = function()
    local tu = assert(parse("int x = 1; // c\n"))
    local toks = assert(tu:tokens())
    local t = {}
    for i, tok in ipairs(toks) do t[i] = tok.kind .. ":" .. tok.text end
    T.eq(table.concat(t, " "),
      "keyword:int identifier:x punctuation:= literal:1 punctuation:; comment:// c")
    T.eq(toks[2].line, 1)
    T.eq(toks[2].column, 5)
    T.eq(toks[2].pos, 5)
    T.eq(#find(tu, "x"):tokens(), 4)
    local v, err = tu:tokens("/lust-test/nope.h")
    T.eq(v, nil)
    T.eq(err, "no file '/lust-test/nope.h' in the translation unit")
  end,

  includes_and_skipped = function()
    local tu = assert(parse())
    local incs = tu:includes()
    T.eq(incs[1].file, MAIN)
    T.eq(incs[1].depth, 0)
    T.eq(incs[1].from, nil)
    local inc
    for _, i in ipairs(incs) do
      if i.file == "/lust-test/inc.h" then inc = i end
    end
    T.eq(inc.from, MAIN)
    T.eq(inc.line, 2)
    T.eq(inc.column, 10) -- (the file name in the directive)
    T.eq(inc.depth, 1)
    -- (needs the detailed preprocessing record)
    T.eq(#tu:skipped(MAIN), 0)
    tu = assert(parse(nil, { detailed_preprocessing = true }))
    local skipped = assert(tu:skipped(MAIN))
    T.eq(#skipped, 1)
    T.eq(skipped[1].file, MAIN)
    T.eq(SRC:sub(skipped[1].start, skipped[1].stop), "#if 0\nskipped\n#endif")
    assert(#tu:skipped() >= 1)
  end,

  visit = function()
    local tu = assert(parse())
    local root = tu:cursor()
    -- only the direct children by default
    local n = 0
    T.eq(root:visit(function() n = n + 1 end), false)
    T.eq(n, #root:children())
    -- recurse, with the parents
    local seen = {}
    root:visit(function(c, parent)
      if c:kind() == "FieldDecl" then seen[#seen + 1] = parent:name() .. "." .. c:name() end
      return c:ismainfile() and "recurse" or "continue"
    end)
    T.eq(table.concat(seen, " "), "point.x point.y point.flags .a point.inner .a u.i u.d")
    -- break
    n = 0
    T.eq(root:visit(function()
      n = n + 1
      if n == 3 then return "break" end
      return "continue"
    end), true)
    T.eq(n, 3)
    -- errors in fn come through
    T.raises(function() root:visit(function() error("boom") end) end, "boom")
    T.raises(function() root:visit(function() return 1 end) end,
      "visit callback must return nil, 'continue', 'recurse' or 'break', not number")
    T.raises(function() root:visit(function() return "nope" end) end, "not string")
    -- nested
    n = 0
    root:visit(function(c)
      if c:kind() == "StructDecl" then
        c:visit(function() n = n + 1 end)
      end
    end)
    assert(n > 4)
  end,

  close = function()
    local tu = assert(parse())
    local c = find(tu, "point")
    local ty = c:type()
    tu:close()
    tu:close()
    T.raises(function() tu:cursor() end, "translation unit is closed")
    T.raises(function() c:name() end, "translation unit is closed")
    T.raises(function() ty:size() end, "translation unit is closed")
    T.eq(tostring(c), "cursor (closed)")
    T.eq(tostring(ty), "type (closed)")
    -- closed within a visit: it ends, the AST is freed after it
    tu = assert(parse())
    local n = 0
    T.eq(tu:cursor():visit(function(x)
      n = n + 1
      tu:close()
      T.raises(function() x:name() end, "translation unit is closed")
      return "recurse"
    end), true)
    T.eq(n, 1)
    T.raises(function() tu:cursor() end, "translation unit is closed")
  end,

  equality = function()
    local tu = assert(parse())
    local a, b = find(tu, "point"), find(tu, "point")
    assert(a == b)
    assert(a ~= find(tu, "u"))
    T.eq(a:hash(), b:hash())
    T.eq(a:canonical(), a)
    assert(a:type() == b:type())
    assert(a:type() ~= find(tu, "u"):type())
    local other = assert(parse())
    assert(find(other, "point") ~= a)
  end,

  -- A finalizer using lust.clang (another tu) within the allocations of
  -- the methods: neither disturbs the other (the shared scratch).
  methods_during_gc = function()
    local big = assert(parse(big_source(300)))
    local small = assert(parse("struct q { int a; };\n"))
    local q = find(small, "q")
    local n = T.during_gc(function()
      for _ = 1, 3 do
        local count = 0
        big:cursor():visit(function(c, parent)
          if c:kind() == "FieldDecl" then
            local name = c:name()
            assert(parent:name():match("^s%d+$"), parent:name())
            assert(name == "b" or name == "c" or name:match("^a%d+$"), name)
            assert(c:type():name():match("^[a-z ]+[%*%[%]%d]*$"), c:type():name())
            count = count + 1
          end
          return "recurse"
        end)
        T.eq(count, 900)
        T.eq(#big:tokens(), 300 * 18)
        T.eq(#big:cursor():children(), 300)
        T.eq(big:cursor():children()[300]:usr(), "c:@S@s300")
      end
    end, function()
      T.eq(q:name(), "q")
      T.eq(q:usr(), "c:@S@q")
      T.eq(#small:tokens(), 8)
      T.eq(names(q:type():fields()), "a")
    end)
    assert(n > 0, "no finalizer ran")
  end,

  -- A finalizer closing the tu a method works on: it raises, nothing
  -- crashes.
  closed_during_gc = function()
    -- (many includes and warnings, too)
    local src, unsaved = { big_source(300) }, {}
    for i = 1, 300 do
      src[#src + 1] = string.format('#include "h%d.h"\n#warning w%d', i, i)
      unsaved["/lust-test/h" .. i .. ".h"] = "int h" .. i .. ";\n"
    end
    unsaved[MAIN] = table.concat(src, "\n") .. "\n"
    for _, method in ipairs { "tokens", "includes", "diagnostics", "children", "visit" } do
      local big = assert(clang.parse(MAIN, nil, { unsaved = unsaved }))
      T.eq(#big:diagnostics(), 300)
      local ok, err
      T.during_gc(function()
        ok, err = pcall(function()
          for _ = 1, 5 do
            if method == "children" then
              for _, c in ipairs(big:cursor():children()) do c:name() end
            elseif method == "visit" then
              big:cursor():visit(function(c) c:name() return "recurse" end)
            else
              big[method](big)
            end
          end
        end)
      end, function() big:close() end)
      if not ok then T.eq(tostring(err):match("translation unit is closed"),
          "translation unit is closed", method) end
    end
  end,
}
