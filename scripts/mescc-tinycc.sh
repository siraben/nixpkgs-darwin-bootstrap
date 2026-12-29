#!/bin/sh
# Use only explicit include paths. The compiler must not remember its
# build directory or search the host's /usr/include.
set -eu
mes_source=$1
nyacc_dir=$2
tinycc_src=$3
mesLoadPath="$mes_source/module:$mes_source/mes/module:$nyacc_dir/module"

# Size the arena for the entire compiler as one translation unit.
MES_PREFIX="$mes_source" \
    GUILE_LOAD_PATH="$mesLoadPath" \
    MES_STACK=6000000 \
    MES_ARENA=60000000 \
    MES_MAX_ARENA=60000000 \
    srcdest="$mes_source/" \
    includedir="$mes_source/include" \
    libdir="$mes_source/lib" \
    "$4" --no-auto-compile -e main \
      "$5" -- \
      -S \
      -o tcc.M1 \
      -I "$tinycc_src" \
      -I "$tinycc_src/include" \
      -I "$mes_source/include" \
      -D BOOTSTRAP=1 \
      -D HAVE_LONG_LONG=1 \
      -D TCC_TARGET_X86_64=1 \
      -D inline= \
      -D CONFIG_TCCDIR="\"\"" \
      -D CONFIG_SYSROOT="\"\"" \
      -D CONFIG_TCC_CRTPREFIX="\"{B}\"" \
      -D CONFIG_TCC_ELFINTERP="\"/mes/loader\"" \
      -D CONFIG_TCC_LIBPATHS="\"{B}\"" \
      -D CONFIG_TCC_SYSINCLUDEPATHS="\"\"" \
      -D TCC_LIBGCC="\"libc.a\"" \
      -D TCC_LIBTCC1="\"libtcc1.a\"" \
      -D CONFIG_TCC_LIBTCC1_MES=0 \
      -D CONFIG_TCCBOOT=1 \
      -D CONFIG_TCC_STATIC=1 \
      -D CONFIG_USE_LIBGCC=1 \
      -D TCC_MES_LIBC=1 \
      -D TCC_VERSION="\"0.9.28-darwin-bootstrap\"" \
      -D ONE_SOURCE=1 \
      "$tinycc_src/tcc.c" \
    > tcc-mescc.stdout 2> tcc-mescc.stderr

test -s tcc.M1
# Remove Mes progress markers from the assembly stream.
"$6" --clean-mescc < tcc.M1 > tcc.clean
mv tcc.clean tcc.M1
grep -q '^:main' tcc.M1
