#!/bin/sh
# MesCC uses NYACC's C99 parser. The release includes its Scheme tables.
set -eu
tarball="$ROOT/tarballs/nyacc-4.0.0.tar.gz"
. "$ROOT/scripts/tarball-sha256s.sh"
boot_verify_tarball "$tarball"

out="$TARGET/nyacc"
rm -rf "$out"
mkdir -p "$out"
cd "$out"
tar -xzf "$tarball" --strip-components=1

# Mes represents parameters as procedures. Its association lists implement
# the persistent maps that NYACC uses for C preprocessor definitions.
boot-patch -p1 < "$SOURCES/mes-darwin/nyacc.patch"
mkdir -p module/ice-9
cp "$SOURCES/mes-darwin/vlist.scm" module/ice-9/
