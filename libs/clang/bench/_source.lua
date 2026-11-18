-- A generated C source of n structs (with a doc comment, fields of a few
-- types and a bitfield each), an enum and a function per struct; parsed
-- from memory, it needs no headers.
return function(n)
  local t = {}
  for i = 1, n do
    t[#t + 1] = string.format([[
/** Struct number %d. */
struct s%d {
  int a; /**< a counter */
  const char *name;
  double v[%d];
  unsigned flags : 3;
  struct s%d *next;
};
enum e%d { E%d_A, E%d_B = %d, E%d_C };
static int f%d(struct s%d *p, int k) { return p->a + k * %d; }
]], i, i, i, i, i, i, i, i, i, i, i, i)
  end
  return table.concat(t)
end
