#!/bin/sh
# Compile the arithmetic helpers with the new GCC. The archive format
# is the same for ELF and Mach-O. The seed linker reads it directly.
set -eu
. "$ROOT/scripts/gcc10-env.sh"
B="$GCC10_BUILD"
LB="$B/x86_64-apple-darwin/libgcc"
tools="$TARGET/darwin-tools/bin"
for tool in as ld nm; do
    test -x "$tools/$tool" || {
        echo "missing $tools/$tool (run step 56)" >&2; exit 1
    }
done

# The probes can link a self-contained main before libgcc exists.
# Give them just the compiler headers and the bootstrap C headers.
GFT="$B/gcc/xgcc -B$tools/ -B$B/gcc/ -mmacosx-version-min=10.15"
GFT="$GFT -nostdlib -nostdinc -isystem $B/gcc/include -isystem $GCC10_SYS"
# Apply the same search path to configure's preprocessing probes.
export CPP="$GFT -E"
gcc10_build_make configure-target-libgcc \
    "GCC_FOR_TARGET=$GFT" "CC_FOR_TARGET=$GFT" SYSROOT_CFLAGS_FOR_TARGET= \
    AS_FOR_TARGET="$tools/as" LD_FOR_TARGET="$tools/ld" \
    AR_FOR_TARGET="$AR" RANLIB_FOR_TARGET="$RANLIB" \
    COMPILER_AS_FOR_TARGET="$tools/as" COMPILER_NM_FOR_TARGET="$tools/nm" \
    NM_FOR_TARGET="$tools/nm" STRIP_FOR_TARGET=false LIPO_FOR_TARGET=false \
    "CFLAGS_FOR_TARGET=-O0 -g0"

# Keep the Darwin and soft-float helpers selected by GCC 10. The compiler
# needs neither executable-stack trampolines nor Microsoft ABI prologues.
# The latter also require a host nm | awk pass to generate .vis files.
# Leave unwinding, TLS and eprintf outside this arithmetic-only archive.
# Pass these as Make expressions for the target's own source directory.
extra="\$(srcdir)/config/darwin-64.c \$(srcdir)/config/i386/cpuinfo.c"
extra="$extra \$(srcdir)/config/i386/sfp-exceptions.c \$(softfp_file_list)"
# libgcc adds -g after CFLAGS_FOR_TARGET, recording the build directory
# in every archive member. Set its own debug flag last.
rm -f "$LB/libgcc.a"
"$MAKE" -C "$LB" libgcc.a -j"${BOOT_GCC10_JOBS:-1}" MAKEINFO=true \
    AR="$AR" AR_FOR_TARGET="$AR" RANLIB="$RANLIB" \
    NM="$tools/nm" LIBGCC2_DEBUG_CFLAGS=-g0 LIB2ADD="$extra" LIB2ADD_ST= \
    LIB2FUNCS_ST=__gcc_bcmp LIB2ADDEH= \
    "LIB2_DIVMOD_EXCEPTION_FLAGS=-fno-exceptions -fno-non-call-exceptions"

# Validate before publishing. The goal test also checks the link map.
"$AR" t "$LB/libgcc.a" > "$LB/libgcc.members"
members=$(grep -c '\.o$' "$LB/libgcc.members")
test "$members" -ge 100
for member in _divdi3.o _udivdi3.o; do
    grep -Fxq "$member" "$LB/libgcc.members"
done
cp "$LB/libgcc.a" "$B/gcc/libgcc.a"
printf 'Installed core libgcc.a with %d objects\n' "$members"
