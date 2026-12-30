#!/bin/sh
# Build the tools the first stdenv uses to unpack and check its inputs.
set -eu
: "${tools:?}" "${coreutils:?}" "${byacc:?}" "${out:?}"
: "${gzip:?}" "${tar:?}" "${diffutils:?}"
export PATH="$byacc/bin:$tools/bin:$coreutils/bin:/usr/bin:/bin" LC_ALL=C
mkdir -p "$out/bin"

# GNU tar 1.12 predates --strip-components. Keep each source directory.
tar xf "$gzip"
tar xf "$tar"
tar xf "$diffutils"

(
    cd gzip-1.2.4
    tcc-darwin-cc -I. -DSTDC_HEADERS -DHAVE_UNISTD_H \
        gzip.c bits.c crypt.c deflate.c getopt.c inflate.c lzw.c \
        trees.c unlzh.c unlzw.c unpack.c unzip.c util.c zip.c -o "$out/bin/gzip"
)

# Both packages use the same C library and Darwin headers.
cat > config.h << 'EOF'
#define STDC_HEADERS 1
#define HAVE_ALLOCA_H 1
#define HAVE_DIRENT_H 1
#define HAVE_FCNTL_H 1
#define HAVE_STDLIB_H 1
#define HAVE_SYS_WAIT_H 1
#define HAVE_TIME_H 1
#define HAVE_UNISTD_H 1
#define HAVE_STRERROR 1
#define HAVE_VPRINTF 1
EOF

(
    cd tar-1.12
    # Git archives split longer names across two USTAR fields.
    boot-patch -s "${ustar:?}"
    # GCC 10 prefixes every member with a POSIX extended header.
    boot-patch -s "${pax:?}"
    rm lib/getdate.c
    byacc -o lib/getdate.c lib/getdate.y
    # getgrgid looks up a single group. It needs no enumeration cursor.
    sed -i '/setgrent ();/d' src/names.c
    cat > config.h << 'EOF'
#include "../config.h"
#define PACKAGE "tar"
#define VERSION "1.12"
#define SIZEOF_UNSIGNED_LONG 8
#define SIZEOF_UNSIGNED_LONG_LONG 8
#define TIME_WITH_SYS_TIME 1
#define HAVE_UTIME_H 1
#define HAVE_FTRUNCATE 1
#define HAVE_GETCWD 1
#define HAVE_GETGRGID 1
#define HAVE_GETPWUID 1
#define HAVE_GETTIMEOFDAY 1
#define HAVE_MEMCPY 1
#define HAVE_MKFIFO 1
EOF
    tcc-darwin-cc -I. -Ilib -DHAVE_CONFIG_H -include stdlib.h \
        -include string.h -include unistd.h -include utime.h \
        lib/argmatch.c lib/backupfile.c lib/error.c lib/fnmatch.c lib/getdate.c \
        lib/getopt.c lib/getopt1.c lib/getversion.c lib/modechange.c lib/msleep.c \
        lib/xgetcwd.c lib/xmalloc.c lib/xstrdup.c \
        src/arith.c src/buffer.c src/compare.c src/create.c src/delete.c src/extract.c \
        src/incremen.c src/list.c src/mangle.c src/misc.c src/names.c src/open3.c \
        src/rtapelib.c src/tar.c src/update.c -o "$out/bin/tar"
)

(
    cd diffutils-2.7
    cat > config.h << 'EOF'
#include "../config.h"
#define NULL_DEVICE "/dev/null"
#define HAVE_DUP2 1
#define HAVE_FORK 1
#define HAVE_LIMITS_H 1
#define REGEX_MALLOC 1
#define vfork fork
EOF
    compile() {
        tcc-darwin-cc -I. -DHAVE_CONFIG_H -include string.h -include alloca.h \
            cmpbuf.c getopt.c getopt1.c version.c "$@"
    }
    compile cmp.c error.c xmalloc.c -o "$out/bin/cmp"
    compile diff.c analyze.c dir.c io.c util.c context.c ed.c ifdef.c \
        normal.c side.c fnmatch.c regex.c -o "$out/bin/diff"
)

# Read the archive with the same pair of tools that will unpack bzip2.
export PATH="$out/bin:$PATH"
tar cf files.tar config.h
gzip -nc files.tar > files.tar.gz
gzip -dc files.tar.gz > copy.tar
cmp files.tar copy.tar
mkdir check
(cd check && tar xf ../copy.tar)
diff -u config.h check/config.h
