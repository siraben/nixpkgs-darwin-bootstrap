#!/bin/sh
# Stage Mes 0.28 with the Darwin headers, syscall layer and configuration.
# boot-patch prepares the MesCC entry point, selects the Darwin sources in
# kaem.run and avoids short-circuit assumptions in __assert_fail.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"

tarball="$ROOT/tarballs/mes-0.28.tar.gz"
boot_verify_tarball "$tarball" || exit 1

work="$TARGET/work/mes-source"
out="$TARGET/mes-source"
rm -rf "$work" "$out"
mkdir -p "$work"
cd "$work"

tar -xzf "$tarball"
mv mes-0.28 "$out"
chmod -R u+w "$out"

# Keep the configuration and Darwin syscall headers identical in both builds.
cp -R "$SOURCES/mes-darwin/include/." "$out/include/"
cp -R "$SOURCES/mes-darwin/lib/." "$out/lib/"
mkdir -p "$out/include/arch"
for header in kernel-stat.h signal.h syscall.h; do
    cp "$out/include/darwin/x86_64/$header" "$out/include/arch/"
done

boot-patch -d "$out" -p1 < "$SOURCES/mes-darwin/bootstrap.patch"

test -f "$out/kaem.run"
test -f "$out/scripts/mescc.scm.in"
test -f "$out/lib/darwin/x86_64-mes-m2/crt1.M1"
grep -q 'MES_VERSION "0.28"' "$out/include/mes/config.h"
