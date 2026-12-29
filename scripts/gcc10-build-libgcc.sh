#!/bin/sh
# xgcc emits the Darwin assembly. Apple's assembler and archive tools
# produce the target Mach-O objects and archive. The ELF build tools
# remain in use for the compiler itself.
set -eu
: "${ROOT:?gcc10-build-libgcc.sh: ROOT must be set}"
. "$ROOT/scripts/gcc10-env.sh"
B="$GCC10_BUILD"
LB="$B/x86_64-apple-darwin/libgcc"
GFT="$B/gcc/xgcc -B$B/gcc/"

gcc10_build_make configure-target-libgcc \
    "GCC_FOR_TARGET=$GFT" "CC_FOR_TARGET=$GFT" \
    AS_FOR_TARGET=/usr/bin/as LD_FOR_TARGET=/usr/bin/ld \
    AR_FOR_TARGET=/usr/bin/ar RANLIB_FOR_TARGET=/usr/bin/ranlib \
    NM_FOR_TARGET=/usr/bin/nm STRIP_FOR_TARGET=/usr/bin/strip \
    LIPO_FOR_TARGET=/usr/bin/lipo "CFLAGS_FOR_TARGET=-O0 -g0"

# No unwinder or TLS in this C-only runtime. Keep libgcc's generated
# flags and definitions, including its mode selection for 128-bit helpers.
rm -f "$LB/libgcc.a"
"$MAKE" -C "$LB" libgcc.a -j1 MAKEINFO=true \
    AR=/usr/bin/ar AR_FOR_TARGET=/usr/bin/ar RANLIB=/usr/bin/ranlib \
    LIB2FUNCS_ST=__gcc_bcmp LIB2ADDEH= \
    "LIB2_DIVMOD_EXCEPTION_FLAGS=-fno-exceptions -fno-non-call-exceptions"

# Validate before publishing. The goal test also checks the link map.
/usr/bin/ar t "$LB/libgcc.a" > "$LB/libgcc.members"
test "$(wc -l < "$LB/libgcc.members")" -ge 100
for member in _divdi3.o _udivdi3.o; do
    grep -Fxq "$member" "$LB/libgcc.members"
done
cp "$LB/libgcc.a" "$B/gcc/libgcc.a"
echo "Installed core libgcc.a with $(wc -l < "$LB/libgcc.members") members"
