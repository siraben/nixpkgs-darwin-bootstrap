#!/bin/sh
# Build the system call support shared by MesCC programs.
set -eu
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
work="$TARGET/work/libmescc"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
/bin/sh "$ROOT/scripts/build-libmescc.sh"
install -d "$TARGET/share/libmescc"
cp libmescc.M1 "$TARGET/share/libmescc/"
