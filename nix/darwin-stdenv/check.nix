# No tool, SDK or runtime paths are supplied to the compiler here.
# Nixpkgs' first Darwin wrappers must find each of them.
{ stdenv, runtimes }:
stdenv.mkDerivation {
  name = "darwin-seed-stage1-check";
  buildCommand = ''
    cat > "framework call.c" << 'EOF_C'
    #include <CoreFoundation/CoreFoundation.h>
    int answer(void) { return CFBooleanGetValue(kCFBooleanTrue) ? 42 : 0; }
    EOF_C
    printf '%s\n' '-c "framework call.c" -o answer.o' > args
    "$CC" @args
    "$AR" rcs libanswer.a answer.o

    cat > client.cc << 'EOF_CXX'
    #include <iostream>
    extern "C" int answer();
    int main() { std::cout << answer() << std::endl; }
    EOF_CXX
    mkdir -p "$out/bin"
    exe="$out/bin/answer"
    "$CXX" -std=c++17 -fprofile-instr-generate client.cc libanswer.a \
        -framework CoreFoundation -o "$exe"
    otool -L "$exe" > libraries
    grep -Fq "${runtimes}/lib/libc++.1.dylib" libraries
    otool -l "$exe" > commands
    grep -q LC_CODE_SIGNATURE commands
    LLVM_PROFILE_FILE="$PWD/answer.profraw" "$exe" > result
    printf '42\n' | cmp - result
    test -s answer.profraw
  '';
}
