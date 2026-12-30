#!/bin/sh
# Build the live-bootstrap Coreutils 5.0 selection with the same TinyCC,
# archiver and Make that build GCC. No configure probes are needed.
set -eu
: "${tools:?}" "${src:?}" "${makefile:?}" "${patches:?}" "${darwinPatches:?}" "${out:?}"
export PATH="$tools/bin:/usr/bin:/bin" LC_ALL=C
export TCC_DARWIN_CACHE_DIR="$PWD/archive-cache"
mkdir -p "$out/bin"
tar -xf "$src" --strip-components=1

# boot-patch modifies existing files. Give the upstream mbstate_t patch
# an empty input for the one header it creates.
: > lib/mbstate_t.h
for patch in $patches; do
    boot-patch -p1 < "$patch"
done
for patch in $darwinPatches; do
    boot-patch -p0 < "$patch"
done

# Darwin paths have no drive letter and only slash separates components.
cat > config.h << 'EOF'
#define _GNU_SOURCE 1
#define __USE_GNU 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1
#define HAVE_DECL_DIRFD 1
#define HAVE_STRINGS_H 1
#define HAVE_TIME_H 1
#define HAVE_SYS_WAIT_H 1
#define HAVE_UTIME_H 1
#define HAVE_STRUCT_UTIMBUF 1
#define RMDIR_ERRNO_NOT_EMPTY ENOTEMPTY
#define FILESYSTEM_PREFIX_LEN(name) 0
#define ISSLASH(c) ((c) == '/')
#include <stddef.h>
#include <limits.h>
#include <locale.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
EOF
for header in fnmatch ftw search; do
    cp "lib/${header}_.h" "lib/$header.h"
done
rm src/dircolors.h

# Keep the upstream program list and use the C compilation rule from
# Make. The Darwin headers supply the constants for errno, char and
# locale categories. Some library files never include config.h.
cp "$makefile" coreutils.mk
cat > bootstrap.mk << 'EOF'
# The bootstrap libc provides dirfd. Omit the fallback that returns -1.
# Set this before Make reads the archive prerequisites.
override LIB_OBJECTS = $(patsubst %,$(LIB_DIR)/%.o,$(filter-out dirfd,$(LIB_SRC)))
# GCC invokes env when testing depcomp, even with an explicit shell.
override BINARIES = $(addprefix $(SRC_DIR)/,env $(COREUTILS))
include coreutils.mk
CC = tcc-darwin-cc
AR = boot-ar
constants = -DCHAR_MIN=% -DENOTEMPTY=% -DRMDIR_ERRNO_NOT_EMPTY=% \
            -DLC_TIME=% -DLC_COLLATE=% -DHAVE_DECL_DIRFD=% -DDIR_TO_FD%
CFLAGS := $(filter-out $(constants),$(CFLAGS)) -include config.h
EOF
make -s -f bootstrap.mk PREFIX="$out" install
for program in "$out"/bin/*; do
    test -x "$program"
done

# Check that install produced working file utilities. Keep the host stat
# as an independent check of the kernel's UTC modification time.
bin="$out/bin"
test "$("$bin/env" -i CHECK=ok "$bin/env")" = CHECK=ok
test -z "$("$bin/env" -i CHECK=ok "$bin/env" -u CHECK)"
"$bin/echo" abc > original
"$bin/cp" original copy
"$bin/mv" copy moved
cmp original moved
"$bin/touch" -t 200002291234.56 moved
test "$(stat -f %m moved)" = 951827696
if "$bin/touch" -d tomorrow moved 2> touch-error; then
    exit 1
fi
case $(cat touch-error) in
    *'use -t'*) ;;
    *) exit 1 ;;
esac
test "$(stat -f %m moved)" = 951827696

# These RFC 1321 vectors also catch lost leading zeroes in the formatter.
: > empty
printf abc > abc
"$bin/md5sum" empty abc > actual
cat > expected << 'EOF'
d41d8cd98f00b204e9800998ecf8427e  empty
900150983cd24fb0d6963f7d28e17f72  abc
EOF
cmp expected actual
