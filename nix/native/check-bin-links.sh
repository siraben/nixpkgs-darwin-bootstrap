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

# Like Apple's libiconv, publish a symbol from another library.
# Give the client only the public library so a lost re-export fails.
ld -dylib -reexport_library libanswer.dylib -lSystem -headerpad_max_install_names \
    -install_name @loader_path/libpublic.dylib -o libpublic.dylib
install_name_tool -id @loader_path/libanswer.dylib libanswer.dylib
install_name_tool libpublic.dylib -change @rpath/old.dylib @loader_path/libanswer.dylib
strip -S libpublic.dylib

# ld64 requests a 32 MiB stack when it links itself. Check that LLD
# writes this value into LC_MAIN and that strip preserves it.
echo 'int answer(void); int main(void) { return answer() != 42; }' > main.c
clang -isysroot "$SDKROOT" -Wl,-stack_size,0x02000000 main.c libpublic.dylib -o main
strip -S -o stripped main
for file in libanswer.dylib libpublic.dylib stripped; do
    lipo "$file" -verify_arch "$arch"
    codesign -f -s - "$file"
    otool -l "$file" > "$file.commands"
    grep -q LC_CODE_SIGNATURE "$file.commands"
done
grep -Eq 'stacksize +33554432$' stripped.commands
./stripped
