#!/bin/sh
# Run in the work directory. The caller supplies the compiler and
# archive tools, then installs the files needed outside this build.
set -eu
headers=$1
fixtures=$2
jobs=$3
logs=$PWD
case "$jobs" in
    '' | 0 | *[!0-9]*)
        echo "invalid GCC build parallelism: $jobs" >&2
        exit 2
        ;;
esac

export LC_ALL=C LANG=C MACOSX_DEPLOYMENT_TARGET=10.6
export CC_FOR_BUILD="$CC" CXX="$CC" CPP="$CC -E" CXXCPP="$CC -E"
# Debug records include the build directory in the objects that GCC
# hashes to identify compatible precompiled headers.
export CFLAGS='' CFLAGS_FOR_BUILD=''
export ac_cv_have_decl_getrlimit=no ac_cv_have_decl_setrlimit=no
export ac_cv_func_getrlimit=no ac_cv_func_setrlimit=no
mkdir -p "$TCC_DARWIN_CACHE_DIR" build/gcc
cd build

# The initial headers deliberately expose only part of libc. Keep the
# decisions about that interface identical for both build paths.
install -m644 "$fixtures/all-gcc-gcc-config.cache" gcc/config.cache
for f in getenv atol asprintf sbrk abort atof getcwd getwd \
    strsignal strstr strverscmp errno snprintf vsnprintf vasprintf \
    malloc realloc calloc free basename getopt clock getpagesize \
    clearerr_unlocked feof_unlocked ferror_unlocked fflush_unlocked \
    fgetc_unlocked fgets_unlocked fileno_unlocked fprintf_unlocked \
    fputc_unlocked fputs_unlocked fread_unlocked fwrite_unlocked \
    getchar_unlocked getc_unlocked putchar_unlocked putc_unlocked; do
    # configure expands the default in its own shell.
    # shellcheck disable=SC2016
    printf 'gcc_cv_have_decl_%s=${gcc_cv_have_decl_%s=no}\n' "$f" "$f" >> gcc/config.cache
done
for d in libiberty build-x86_64-apple-darwin/libiberty; do
    mkdir -p "$d"
    install -m644 "$fixtures/all-gcc-libiberty-config.cache" "$d/config.cache"
done
for d in mpfr mpc; do
    mkdir -p "$d"
    install -m644 "$fixtures/all-gcc-mpfr-config.cache" "$d/config.cache"
done

# Both front ends share the backend, generated tables and single-thread
# configuration. The bootstrap headers do not expose pthreads.
#
# Callers supply -B and -nostdinc. GCC records this command in both
# drivers. Give the headers to Make below and configure the target
# libraries separately so the command is independent of the build path.
echo "== configuring GCC 4.6 (C and C++) =="
if ! ../src/configure \
    --prefix=/darwin-bootstrap \
    --build=x86_64-apple-darwin \
    --host=x86_64-apple-darwin \
    --target=x86_64-apple-darwin \
    --disable-bootstrap --disable-shared --disable-multilib --disable-nls \
    --disable-plugin --disable-lto \
    --enable-languages=c,c++ --disable-threads MAKEINFO=true \
    > "$logs/configure.stdout" 2> "$logs/configure.stderr"; then
    tail -n 30 "$logs/configure.stdout" "$logs/configure.stderr" >&2
    exit 1
fi

# The release scanner already includes bconfig.h. Copy it into the
# build directory so Make never needs to regenerate it with Flex.
cp ../src/gcc/gengtype-lex.c gcc/

echo "== building GCC 4.6 (C and C++) =="
# The source patch removes GCC's /usr/include default. The top-level
# Makefile clears MAKEOVERRIDES, so pass the path through the environment.
export NATIVE_SYSTEM_HEADER_DIR="$headers"
# Autoconf uses ":" when no lex is available. GMP only needs a scanner
# for its optional calculator. Keep configure away from host flex and
# fail if a GCC rule tries to regenerate a scanner from the release.
if ! "$MAKE" -j"$jobs" all-gcc MAKEINFO=true LEX=: FLEX=false \
    CPP="$CPP" AR="$AR" NM="$NM" RANLIB="$RANLIB" STRIP="$STRIP" LIPO="$LIPO" OTOOL="$OTOOL" \
    > "$logs/make-all-gcc.stdout" 2> "$logs/make-all-gcc.stderr"; then
    tail -n 30 "$logs/make-all-gcc.stdout" "$logs/make-all-gcc.stderr" >&2
    exit 1
fi

# GMP used to substitute 1.0 for every base. Require log(2)/log(4)
# from the actual generator. Its input and output must both be present.
test -x gmp/gen-psqr
test -s gmp/mpn/perfsqr.h
grep -Fq ' 4 */ { 32, 0.5000000000000000, 0x2 }' gmp/mpn/mp_bases.c
test -x gcc/cc1
test -x gcc/cc1plus
test -x gcc/g++
# GCC uses gthr-single.h directly when HAVE_GTHR_DEFAULT is absent.
grep -Fxq 'GCC_THREAD_FILE=single' gcc/Makefile
test ! -e gcc/gthr-default.h
./gcc/g++ -v > "$logs/gxx-version.log" 2>&1
grep -Fxq 'Thread model: single' "$logs/gxx-version.log"
./gcc/xgcc -B"$PWD/gcc/" --version > "$logs/xgcc-version.stdout"
# The installed driver must also work outside the build environment.
(
    unset MACOSX_DEPLOYMENT_TARGET
    ./gcc/xgcc -B"$PWD/gcc/" --version > xgcc-default-version.stdout
)
cmp "$logs/xgcc-version.stdout" xgcc-default-version.stdout
cp "$fixtures/all-gcc-xgcc-smoke.c" xgcc-smoke.c
./gcc/xgcc -B"$PWD/gcc/" -nostdinc -S xgcc-smoke.c -o xgcc-smoke.s
test -s xgcc-smoke.s
./gcc/g++ -B"$PWD/gcc/" -nostdinc -x c++ -S xgcc-smoke.c -o gxx-smoke.s
test -s gxx-smoke.s
cat "$logs/xgcc-version.stdout"
