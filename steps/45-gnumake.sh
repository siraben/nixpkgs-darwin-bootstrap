#!/bin/sh
# The first Make is compiled by TinyCC. Use the M2 patcher and the
# configuration headers shipped in the verified release.
set -eu
tarball="$ROOT/tarballs/make-4.4.1.tar.gz"
. "$ROOT/scripts/tarball-sha256s.sh"
boot_verify_tarball "$tarball"

work="$TARGET/work/gnumake"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
tar -xzf "$tarball"
cd make-4.4.1
/bin/sh "$ROOT/scripts/build-gnumake.sh" \
    "$TARGET/bin/tcc-darwin-cc" "$TARGET/bin/boot-patch" \
    "$SOURCES/gnumake/gnumake-4.4.1-bootstrap.patch" \
    "$SOURCES/gnumake/default-bootstrap-smoke.mk"
install -m755 make "$TARGET/bin/make"
