#!/bin/sh
# xgcc emits the Darwin assembly. Apple's assembler and archive tools
# produce the target Mach-O objects and archive. The ELF build tools
# remain in use for the compiler itself.
set -eu
: "${ROOT:?gcc10-build-libgcc.sh: ROOT must be set}"
. "$ROOT/scripts/gcc10-env.sh"
B="$GCC10_BUILD"
LB="$B/x86_64-apple-darwin/libgcc"

# An Intel driver running under Rosetta can select the wrong architecture
# for the /usr/bin developer-tool shims. Resolve the platform tools once
# with native xcrun. Keep GCC's -B search confined to binary tools.
tools="$B/darwin-binutils"
mkdir -p "$tools"
for tool in as ld ar ranlib nm strip lipo; do
    path=$(/usr/bin/xcrun --find "$tool")
    test -x "$path"
    echo "target $tool: $path"
    ln -sf "$path" "$tools/$tool"
done

# The bootstrap headers are already an absolute directory. Prepending the
# build sysroot to them a second time makes even <stdio.h> unreachable.
GFT="$B/gcc/xgcc -B$tools/ -B$B/gcc/ -mmacosx-version-min=10.15"
GFT="$GFT -nostdinc -isystem $B/gcc/include -isystem $GCC10_SYS"
# Apply the same search path to configure's preprocessing probes.
export CPP="$GFT -E"
gcc10_build_make configure-target-libgcc \
    "GCC_FOR_TARGET=$GFT" "CC_FOR_TARGET=$GFT" SYSROOT_CFLAGS_FOR_TARGET= \
    AS_FOR_TARGET="$tools/as" LD_FOR_TARGET="$tools/ld" \
    AR_FOR_TARGET="$tools/ar" RANLIB_FOR_TARGET="$tools/ranlib" \
    COMPILER_AS_FOR_TARGET="$tools/as" COMPILER_NM_FOR_TARGET="$tools/nm" \
    NM_FOR_TARGET="$tools/nm" STRIP_FOR_TARGET="$tools/strip" \
    LIPO_FOR_TARGET="$tools/lipo" "CFLAGS_FOR_TARGET=-O0 -g0"

# Keep the Darwin and soft-float helpers selected by GCC 10. The compiler
# needs neither executable-stack trampolines nor Microsoft ABI prologues.
# The latter also require a host nm | awk pass to generate .vis files.
# Leave unwinding, TLS and eprintf outside this arithmetic-only archive.
# Pass these as Make expressions for the target's own source directory.
extra="\$(srcdir)/config/darwin-64.c \$(srcdir)/config/i386/cpuinfo.c"
extra="$extra \$(srcdir)/config/i386/sfp-exceptions.c \$(softfp_file_list)"
# Darwin ar and ranlib otherwise record the build time, uid and gid.
export ZERO_AR_DATE=1
rm -f "$LB/libgcc.a"
"$MAKE" -C "$LB" libgcc.a -j"${BOOT_GCC10_JOBS:-1}" MAKEINFO=true \
    AR="$tools/ar" AR_FOR_TARGET="$tools/ar" RANLIB="$tools/ranlib" \
    NM="$tools/nm" LIB2ADD="$extra" LIB2ADD_ST= \
    LIB2FUNCS_ST=__gcc_bcmp LIB2ADDEH= \
    "LIB2_DIVMOD_EXCEPTION_FLAGS=-fno-exceptions -fno-non-call-exceptions"

# Validate before publishing. The goal test also checks the link map.
"$tools/ar" t "$LB/libgcc.a" > "$LB/libgcc.members"
# Some versions of ar also list the __.SYMDEF table of contents.
members=$(grep -c '\.o$' "$LB/libgcc.members")
test "$members" -ge 100
for member in _divdi3.o _udivdi3.o; do
    grep -Fxq "$member" "$LB/libgcc.members"
done
cp "$LB/libgcc.a" "$B/gcc/libgcc.a"
printf 'Installed core libgcc.a with %d objects\n' "$members"
