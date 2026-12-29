#!/bin/sh
# Supply the shell track's paths to the common Mes libc build.
set -eu
case "$1" in
    libc) base= ;;
    libc-tcc) base="$TARGET/share/libc" ;;
    *) exit 2 ;;
esac
work="$TARGET/work/$1"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
export MES_PREFIX="$TARGET/mes-source"
export GUILE_LOAD_PATH="$MES_PREFIX/module:$MES_PREFIX/mes/module:$TARGET/nyacc/share/nyacc-1.09.1/module"
export MES="$TARGET/bin/mes-m2" MESCC="$TARGET/share/mescc-trivial/mescc.scm"
export M1="$TARGET/bin/M1" HEX2="$TARGET/bin/hex2" M1_SPLIT="$TARGET/bin/m1-split"
exec /bin/sh "$ROOT/scripts/build-mescc-libc.sh" "$1" \
    "$SOURCES/mescc-libc-fixtures/libc-config.sh" "$TARGET/share/$1" "$base"
