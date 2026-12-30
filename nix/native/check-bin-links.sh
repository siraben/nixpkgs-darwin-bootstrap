# shellcheck shell=bash
# Exercise the installed Darwin tool names through a loadable library.
set -eu -o pipefail
ld -v
cat > answer.s << 'EOF_AS'
.text
.globl _answer
_answer:
    movl $42, %eax
    retq
EOF_AS
as -arch x86_64 -o answer.o answer.s
ar rc libanswer.a answer.o
ranlib -t libanswer.a
ld -dylib -all_load libanswer.a -lSystem -headerpad_max_install_names \
    -install_name @rpath/old.dylib -o libanswer.dylib
install_name_tool -id @loader_path/libanswer.dylib libanswer.dylib

echo 'int answer(void); int main(void) { return answer() != 42; }' > main.c
clang -isysroot "$SDKROOT" main.c libanswer.dylib -o main
strip -S -o stripped main
lipo stripped -verify_arch x86_64
for file in libanswer.dylib stripped; do
    otool -l "$file" > commands
    grep -q LC_CODE_SIGNATURE commands
done
./stripped
