#!/bin/sh
# Stage Mes 0.27.1 with the Darwin headers, syscall layer and configuration.
# boot-patch prepares the MesCC entry point, selects the Darwin sources in
# kaem.run and avoids short-circuit assumptions in __assert_fail.
set -eu
. "$ROOT/scripts/tarball-sha256s.sh"

tarball="$ROOT/tarballs/mes-0.27.1.tar.gz"
boot_verify_tarball "$tarball" || exit 1

work="$TARGET/work/mes-source"
out="$TARGET/mes-source"
rm -rf "$work" "$out"
mkdir -p "$work"
cd "$work"

tar -xzf "$tarball"
mv mes-0.27.1 "$out"
## Make the whole tree writable: this step writes config.h and
## include/arch below, and the perl helper edits __assert_fail.c.
chmod -R u+w "$out"

## Drop the Darwin-specific include + lib layered over the upstream tree.
cp -R "$SOURCES/mes-darwin/include/." "$out/include/"
cp -R "$SOURCES/mes-darwin/lib/."     "$out/lib/"

## Write mes config.h (replaces what the upstream configure script
## would have generated).  Content matches packages.nix's
## mesDarwinConfigH.  The #ifndef __M2__ guard skips the typedefs
## when M2-Planet compiles this header (M2-Planet defines __M2__).
mkdir -p "$out/include/mes"
cat > "$out/include/mes/config.h" <<'CFG'
#ifndef _MES_CONFIG_H
#undef SYSTEM_LIBC
#define MES_VERSION "0.27.1"
#ifndef __M2__
typedef unsigned long uintptr_t;
typedef unsigned long size_t;
typedef long ssize_t;
typedef long intptr_t;
typedef long ptrdiff_t;
#define __MES_SIZE_T
#define __MES_SSIZE_T
#define __MES_INTPTR_T
#define __MES_UINTPTR_T
#define __MES_PTRDIFF_T
#endif
#endif
CFG

## Point arch/ at darwin/x86_64 layer.  Mes sources include
## <arch/...>; upstream configure would select the kernel/cpu dir.
mkdir -p "$out/include/arch"
cp "$out/include/darwin/x86_64/kernel-stat.h" "$out/include/arch/kernel-stat.h"
cp "$out/include/darwin/x86_64/signal.h"      "$out/include/arch/signal.h"
cp "$out/include/darwin/x86_64/syscall.h"     "$out/include/arch/syscall.h"

boot-patch -d "$out" -p1 < "$SOURCES/mes-darwin/bootstrap.patch"

## Sanity checks (same as the Nix recipe): the exact files steps 17,
## 18, and 20 consume must exist, and config.h must carry the version
## and typedefs written above.
test -f "$out/kaem.run"
test -f "$out/scripts/mescc.scm.in"
test -f "$out/lib/darwin/x86_64-mes-m2/crt1.M1"
test -f "$out/include/darwin/x86_64/syscall.h"
test -f "$out/include/arch/kernel-stat.h"
test -f "$out/include/arch/signal.h"
test -f "$out/include/arch/syscall.h"
grep -q 'MES_VERSION "0.27.1"' "$out/include/mes/config.h"
grep -q 'typedef unsigned long uintptr_t' "$out/include/mes/config.h"
