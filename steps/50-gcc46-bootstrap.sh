#!/bin/sh
# Install a driver over the same front ends and binary tools that built
# libgcc. Check C preprocessing, ELF assembly and a real libgcc call.
set -eu
out="$TARGET/gcc46-bootstrap"
rm -rf "$out"
mkdir -p "$out/bin" "$out/share/darwin-bootstrap"
gcc="$out/bin/gcc"
install -m755 "$SOURCES/gcc46-scripts/elf-driver.sh" "$gcc"
ln -s gcc "$out/bin/cc"
ln -s gcc "$out/bin/gcc-4.6"

cd "$out/share/darwin-bootstrap"
cat > answer.h << 'C'
int answer(int);
C
cat > answer.c << 'C'
#include "answer.h"
int answer(int x) { return x + 40; }
C
cat > main.c << 'C'
#include "answer.h"
int main(void) {
    volatile unsigned __int128 divisor = 2;
    return answer(INPUT) == 42 ? 84 / divisor : 1;
}
C

# A caller's include path must not enter GCC's header search.
CPATH="$PWD" "$gcc" -DINPUT=2 -v -E main.c -o main.i 2> headers.log
grep -q 'answer(2)' main.i
headers=
while IFS= read -r line; do
    if [ "$line" = '#include <...> search starts here:' ]; then
        IFS= read -r headers
        IFS= read -r end
        test "$end" = 'End of search list.'
        break
    fi
done < headers.log
test "$headers" = " $TARGET/tcc-darwin-cc-root/include/tcc-darwin-bootstrap"
"$gcc" -DINPUT=2 -S main.c -o main.s
grep -q '^_main:' main.s
"$gcc" -c main.s -o main.o
"$gcc" -v -MMD -c answer.c -o answer.o 2> verbose.log
grep -q 'answer[.]h' answer.d
test "$(od -An -tx1 -N4 answer.o | tr -d ' \n')" = 7f454c46
"$gcc" main.o answer.o -o smoke
status=0
./smoke || status=$?
test "$status" = 42 || {
    echo "GCC 4.6 C program returned $status" >&2; exit 1
}
