#!/bin/sh
# Exercise the bootstrap GCC 10 driver with the system SDK, assembler
# and linker. Check both program results and the origin of libgcc code.
set -eu
# Older GCC versions infer an invalid release number from current Darwin.
export MACOSX_DEPLOYMENT_TARGET=10.15
export PATH=/usr/bin:/bin

ROOT="${ROOT:-$(cd -- "$(dirname -- "$0")/.." && pwd)}"
TARGET="${TARGET:-$ROOT/target}"
B="${GCC10_BUILD:-$TARGET/work/gcc10-all-gcc/build}"

test -x "$B/gcc/xgcc" || {
    echo "GOAL FAIL: no xgcc at $B/gcc/xgcc (run steps 54/55)" >&2; exit 2
}

t=$(mktemp -d "${TMPDIR:-/tmp}/gcc10-goal.XXXXXX")
trap 'rm -rf "$t"' EXIT
cat > "$t/hello.c" << 'C'
static int fib(int n) {
    return n < 2 ? n : fib(n - 1) + fib(n - 2);
}

int main(void) {
    return fib(10) == 55 ? 7 : 1;
}
C

SDK=$(xcrun --sdk macosx --show-sdk-path)
test -d "$SDK"
SDKROOT="$SDK" "$B/gcc/xgcc" -v -B"$B/darwin-binutils/" -B"$B/gcc/" -O1 "$t/hello.c" -o "$t/hello" || {
    echo "GOAL FAIL: xgcc did not compile/link" >&2; exit 2
}
rc=0
"$t/hello" || rc=$?
if [ "$rc" -ne 7 ]; then
    echo "GOAL FAIL: program returned $rc (want 7)" >&2
    exit 1
fi

# Exercise arithmetic wider than the host's hardware division instruction.
# libSystem also exports these helpers, so successful linking alone is not
# proof: require the link map to show extraction from our core archive.
cat > "$t/runtime.c" << 'C'
extern __int128 __divti3(__int128, __int128);
extern unsigned __int128 __udivti3(unsigned __int128, unsigned __int128);
int main(void) {
    __int128 n = (((__int128)1) << 100) + 6;
    __int128 q = (((__int128)1) << 99) + 3;
    if (__divti3(n, 2) != q) return 1;
    if (__divti3(-n, 2) != -q) return 2;
    if (__udivti3((unsigned __int128)n, 2) != (unsigned __int128)q) return 3;
    return 7;
}
C
SDKROOT="$SDK" "$B/gcc/xgcc" -v -B"$B/darwin-binutils/" -B"$B/gcc/" -O0 "$t/runtime.c" \
    -Wl,-map,"$t/runtime.map" -o "$t/runtime" || {
        echo "GOAL FAIL: core libgcc test did not compile/link" >&2; exit 2
    }
for member in _divdi3.o _udivdi3.o; do
    if ! grep -F "$B/gcc/libgcc.a($member)" "$t/runtime.map" > /dev/null; then
        echo "GOAL FAIL: core libgcc test did not load $member from the bootstrap archive" >&2
        exit 1
    fi
done
rc=0
"$t/runtime" || rc=$?
if [ "$rc" -ne 7 ]; then
    echo "GOAL FAIL: core libgcc test returned $rc (want 7)" >&2
    exit 1
fi
echo "GOAL PASS: from-seed xgcc-10 compiled & ran C and core libgcc division (both returned 7)"
