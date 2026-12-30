# shellcheck shell=bash
# Exercise the installed Darwin tool names through a loadable library.
set -eu -o pipefail
: "${arch:?}"
ld -v
cat > answer.s << 'EOF_AS'
.text
.globl _answer
_answer:
EOF_AS
case "$arch" in
    x86_64) printf '    %s\n' "movl \$42, %eax" retq ;;
    arm64) printf '    %s\n' "mov w0, #42" ret ;;
    *) exit 1 ;;
esac >> answer.s
as -arch "$arch" -o answer.o answer.s
ar rc libanswer.a answer.o
ranlib -t libanswer.a
ld -dylib -all_load libanswer.a -lSystem -headerpad_max_install_names \
    -install_name @rpath/old.dylib -o libanswer.dylib
install_name_tool -id @loader_path/libanswer.dylib libanswer.dylib

echo 'int answer(void); int main(void) { return answer() != 42; }' > main.c
clang -isysroot "$SDKROOT" main.c libanswer.dylib -o main
strip -S -o stripped main
for file in libanswer.dylib stripped; do
    lipo "$file" -verify_arch "$arch"
    codesign -f -s - "$file"
    otool -l "$file" > commands
    grep -q LC_CODE_SIGNATURE commands
done
./stripped
