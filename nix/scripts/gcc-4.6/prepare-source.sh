#!/bin/sh
# Apply the reviewed Darwin changes and bind GCC's native includes to
# the same bootstrap headers its build compiler uses.
set -eu
"${BOOT_PATCH:?}" -p1 -d src < "${PREPARE_SOURCE_PATCH:?}"
headers=${1:?bootstrap include directory required}
test -d "$headers"
{
    printf 'NATIVE_SYSTEM_HEADER_DIR = %s\n' "$headers"
    cat src/gcc/Makefile.in
} > src/gcc/Makefile.new
mv src/gcc/Makefile.new src/gcc/Makefile.in

# The bootstrap libc's headers do not always supply NULL transitively.
cat >> src/gmp/gmp-impl.h <<'EOF'

#ifndef NULL
#define NULL ((void *)0)
#endif
EOF
