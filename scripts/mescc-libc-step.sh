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
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
exec /bin/sh "$ROOT/scripts/build-mescc-libc.sh" "$1" \
    "$SOURCES/mescc-libc-fixtures/libc-config.sh" "$TARGET/share/$1" "$base"
