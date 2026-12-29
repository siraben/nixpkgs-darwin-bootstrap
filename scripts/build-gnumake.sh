#!/bin/sh
# Build GNU Make from the release configuration headers. No configure,
# generated source edits or existing Make installation are required.
set -eu
cc=$1
patcher=$2
smoke=$4
"$patcher" -p1 < "$3"
cat src/mkconfig.h src/mkcustom.h > src/config.h
cp lib/glob.in.h lib/glob.h
cp lib/fnmatch.in.h lib/fnmatch.h

cat >> src/config.h << 'BOOTCFG'
#ifndef BOOT_EXTRA_DEFS
#define BOOT_EXTRA_DEFS 1
#define HAVE_ATEXIT 1
#define HAVE_DIRENT_H 1
#define HAVE_DUP2 1
#define HAVE_FCNTL_H 1
#define HAVE_FDOPEN 1
#define HAVE_GETCWD 1
#define HAVE_GETTIMEOFDAY 1
#define HAVE_INTTYPES_H 1
#define HAVE_ISATTY 1
#define HAVE_LIMITS_H 1
#define HAVE_LOCALE_H 1
#define HAVE_MEMORY_H 1
#define HAVE_MKSTEMP 1
#define HAVE_SETVBUF 1
#define HAVE_SIGSETMASK 1
#define HAVE_STDINT_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRDUP 1
#define HAVE_STRERROR 1
#define HAVE_STRINGS_H 1
#define HAVE_STRING_H 1
#define HAVE_STRTOLL 1
#define HAVE_SYS_FILE_H 1
#define HAVE_SYS_PARAM_H 1
#define HAVE_SYS_RESOURCE_H 1
#define HAVE_SYS_SELECT_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TIME_H 1
#define HAVE_SYS_WAIT_H 1
#define HAVE_TTYNAME 1
#define HAVE_UMASK 1
#define HAVE_UNISTD_H 1
#define HAVE_WAITPID 1
#define STDC_HEADERS 1
#define MAKE_JOBSERVER 1
#define MAKE_SYMLINKS 1
#endif
BOOTCFG

compile() {
    "$cc" -DBOOTSTRAP_MAKE -I./src -I./lib -DHAVE_CONFIG_H \
        '-DLIBDIR="/no-bootstrap-make-lib"' '-DLOCALEDIR="/no-bootstrap-make-locale"' \
        -DPOSIX=1 -DNO_ARCHIVES=1 -DNO_OUTPUT_SYNC=1 -DO_TMPFILE=020000000 \
        -DFILE_TIMESTAMP_HI_RES=0 -Dalloca=malloc \
        -DHAVE_DECL_BSD_SIGNAL=0 -DHAVE_DECL_GETLOADAVG=0 \
        -DHAVE_DECL_SYS_SIGLIST=0 -DHAVE_DECL__SYS_SIGLIST=0 -DHAVE_DECL___SYS_SIGLIST=0 \
        -DPATH_SEPARATOR_CHAR=0x3a '-DSCCS_GET="get"' "$@"
}

set --
for source in \
    src/commands.c src/default.c src/dir.c src/expand.c src/file.c \
    src/function.c src/getopt.c src/getopt1.c src/guile.c src/hash.c \
    src/implicit.c src/job.c src/load.c src/loadapi.c src/main.c src/misc.c \
    src/output.c src/read.c src/remake.c src/rule.c src/shuffle.c src/signame.c \
    src/strcache.c src/variable.c src/version.c src/vpath.c lib/fnmatch.c \
    lib/glob.c src/remote-stub.c src/posixos.c; do
    object=${source##*/}
    object=${object%.c}.o
    if ! compile -c "$source" -o "$object" > "$object.stdout" 2> "$object.stderr"; then
        cat "$object.stderr" >&2
        exit 1
    fi
    set -- "$@" "$object"
done
if ! compile -o make "$@" > make-link.stdout 2> make-link.stderr; then
    cat make-link.stderr >&2
    exit 1
fi
./make --version > make-version.stdout 2> make-version.stderr
grep -q 'GNU Make 4.4.1' make-version.stdout
test ! -s make-version.stderr

# Exercise the actual child environment, wait status and Make's own
# directory handling. A failing recipe must fail the whole build.
cp "$smoke" bootstrap-smoke.mk
printf '#!/bin/sh\nprintf "found\\n" > direct.out\n' > bootstrap-path-check
chmod +x bootstrap-path-check
export LC_ALL=C MAKEFLAGS='' MFLAGS='' PATH="$PWD:$PATH"
# Automake feeds this feature test through a pipe. Make copies stdin
# into a temporary file, then expands a nested variable in the recipe.
# Keep the redirection in the recipe so the shell supplies echo.
# shellcheck disable=SC2016 # Make expands both dollar signs.
printf 'key = value\nvalue = ok\nall:\n\t@echo "$($(key))" > stdin.out\n' | ./make -f -
grep -qx ok stdin.out
if ! ./make -j2 -f bootstrap-smoke.mk > make-smoke.stdout 2> make-smoke.stderr ||
    test -s make-smoke.stderr; then
    cat make-smoke.stderr >&2
    exit 1
fi
pwd -P | cmp - serial.out
printf 'a\nb\n' | cmp - parallel.out
printf 'found\n' | cmp - direct.out
for target in fail signal; do
    status=0
    ./make -f bootstrap-smoke.mk "$target" > "$target.stdout" 2> "$target.stderr" || status=$?
    if [ "$status" != 2 ]; then
        echo "make $target returned $status, expected 2" >&2
        exit 1
    fi
done
grep -q 'Error 23' fail.stderr
grep -q 'Terminated' signal.stderr
