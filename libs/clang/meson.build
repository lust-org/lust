# lust.clang: libclang (clang's C interface) through the Lua C API, to
# parse C sources and walk their AST, types, comments and tokens.
#
# libclang is a dynamic dependency (and a big one, libLLVM comes with it),
# so it must never end up in the NEEDED list of `lust`: the library is
# built as a .so only (lib_embed = false), which `lust` loads from its
# cmoddir on `require`. An `ffi` library with ffi.load() would avoid the
# build dependency, but needs a cdef of all of Index.h on every require,
# and FFI callbacks can't take the CXCursor structs clang_visitChildren
# passes by value.
#
# libclang has no pkg-config file, find-libclang.py looks in the places
# the distributions use (-D libclang_prefix=... overrides it). Without it
# the library is left out, unless -D clang=enabled.
lib_embed = false
lib_sources = files('clang.c')

clang_feature = get_option('clang')
if clang_feature.disabled()
  lib_skip = 'disabled (-D clang=disabled)'
else
  found = run_command(
    py,
    files('find-libclang.py'),
    get_option('libclang_prefix'),
    check: false,
  )
  if found.returncode() != 0
    lib_skip = found.stdout().strip()
  else
    clang_dirs = found.stdout().strip().split('\n')
    clang_inc = include_directories(clang_dirs[0])
    libclang = cc.find_library('clang', dirs: [clang_dirs[1]], required: false)
    if not libclang.found()
      lib_skip = 'libclang.so in @0@ is not usable'.format(clang_dirs[1])
    elif not cc.has_function(
      # (17: the operator kinds of expressions; Ubuntu 24.04 has 18)
      'clang_getCursorBinaryOperatorKind',
      prefix: '#include <clang-c/Index.h>',
      dependencies: libclang,
      include_directories: clang_inc,
    )
      lib_skip = 'libclang in @0@ is too old, 17 or newer is needed'.format(clang_dirs[1])
    else
      # The names of the cursor and type kinds, from the very header the
      # library is compiled with.
      clang_kinds = custom_target(
        'clang_kinds',
        output: 'clang_kinds.h',
        command: [
          py,
          files('gen-kinds.py'),
          clang_dirs[0] / 'clang-c' / 'Index.h',
          '@OUTPUT@',
        ],
      )
      lib_sources += clang_kinds
      lib_deps = [
        libclang,
        # (dladdr, to find clang's resource directory; in libc on current
        # glibc and musl)
        dependency('dl', required: false),
        declare_dependency(
          # (clang_kinds.h is generated into the build dir of libs/clang/,
          # the targets are defined in libs/lust/)
          include_directories: [clang_inc, include_directories('.')],
          sources: clang_kinds,
        ),
      ]
    endif
  endif
  if lib_skip != '' and clang_feature.enabled()
    error('clang: ' + lib_skip)
  endif
endif
