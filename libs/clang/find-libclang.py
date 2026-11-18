#!/usr/bin/env python3
"""Find libclang (headers and library) for libs/clang/meson.build.

usage: find-libclang.py [PREFIX]

libclang has no pkg-config file, and the distributions put it in
different places:

  Arch     /usr/include/clang-c, /usr/lib/libclang.so
  Fedora   /usr/include/clang-c, /usr/lib64/libclang.so
  Ubuntu   /usr/lib/llvm-<n>/include/clang-c, /usr/lib/llvm-<n>/lib/libclang.so
  Alpine   /usr/lib/llvm<n>/include/clang-c, /usr/lib/llvm<n>/lib/libclang.so

With PREFIX only that one is looked at, else /usr, /usr/local and then
the versioned LLVM prefixes, the newest first. A prefix counts if it has
<prefix>/include/clang-c/Index.h and <prefix>/lib{,64}/libclang.so.

Prints the include and the library directory, one per line. Without a
usable prefix it prints the reason and exits with status 1.
"""

import glob
import re
import sys
from pathlib import Path


def version_key(path):
    """Sort key: the LLVM major version in the directory name (llvm-18: 18)."""
    m = re.search(r"(\d+)$", path)
    return int(m.group(1)) if m else -1


def candidates():
    """The prefixes to look at, in order of preference."""
    versioned = glob.glob("/usr/lib/llvm-[0-9]*") + glob.glob("/usr/lib/llvm[0-9]*")
    versioned += glob.glob("/usr/lib64/llvm[0-9]*")
    return ["/usr", "/usr/local"] + sorted(versioned, key=version_key, reverse=True)


def usable(prefix):
    """(include dir, library dir) of prefix, or None."""
    p = Path(prefix)
    inc = p / "include"
    if not (inc / "clang-c" / "Index.h").is_file():
        return None
    for lib in (p / "lib", p / "lib64"):
        if (lib / "libclang.so").exists():
            return str(inc), str(lib)
    return None


def main():
    prefixes = [sys.argv[1]] if len(sys.argv) > 1 and sys.argv[1] else candidates()
    for prefix in prefixes:
        found = usable(prefix)
        if found:
            print("\n".join(found))
            return 0
    print(f"libclang not found (looked in {', '.join(prefixes)})")
    return 1


if __name__ == "__main__":
    sys.exit(main())
