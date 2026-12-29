#!/bin/sh
# All generations compile the same translation unit with the same target
# definitions. Use a private include tree, with TinyCC headers taking priority.
set -eu
cc=$1
mes_source=$2
tinycc_src=$3
object=$4
mkdir include
cp -R "$mes_source/include/." include/
chmod -R u+w include
cp -R "$tinycc_src/include/." include/
# Each self-built compiler links the SysV runtime. Its setjmp saves
# eight words. The Mes header has room for only three.
cp "$SOURCES/tcc-darwin/headers/setjmp.h" include/
# Use a relative input name so the ELF FILE symbol is just "tcc.c".
work=$PWD
cd "$tinycc_src"
unset C_INCLUDE_PATH CPATH LIBRARY_PATH
exec "$cc" -c \
    -I"$work/include" \
    -DBOOTSTRAP=1 \
    -DHAVE_LONG_LONG=1 \
    -DHAVE_FLOAT=1 \
    -DHAVE_SETJMP=1 \
    -DTCC_TARGET_X86_64=1 \
    -Dinline= \
    -D'CONFIG_TCCDIR=""' \
    -D'CONFIG_TCC_SYSINCLUDEPATHS=""' \
    -D'CONFIG_SYSROOT=""' \
    -D'CONFIG_TCC_CRTPREFIX="{B}"' \
    -D'CONFIG_TCC_ELFINTERP="/mes/loader"' \
    -D'CONFIG_TCC_LIBPATHS="{B}"' \
    -D'TCC_LIBGCC="libc.a"' \
    -D'TCC_LIBTCC1="libtcc1.a"' \
    -DCONFIG_TCC_LIBTCC1_MES=0 \
    -DCONFIG_TCCBOOT=1 \
    -DCONFIG_TCC_STATIC=1 \
    -DCONFIG_USE_LIBGCC=1 \
    -DTCC_MES_LIBC=1 \
    -D'TCC_VERSION="0.9.28-darwin-bootstrap"' \
    -DONE_SOURCE=1 \
    tcc.c \
    -o "$work/$object"
