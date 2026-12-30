# The wrappers must find the tools, SDK and runtime. Stage 1 supplies
# our libc++. The rebuilt compilers use Apple's interface stubs.
{
  stdenv,
  name,
  libcxx ? "/usr/lib/libc++.1.dylib",
}:
let
  cpu =
    if stdenv.hostPlatform.isAarch64 then
      "-mcpu=generic -march=armv8-a+nolse -moutline-atomics"
    else
      "";
in
stdenv.mkDerivation {
  inherit name;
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
    grep -Fq "${libcxx}" libraries
    otool -l "$exe" > commands
    grep -q LC_CODE_SIGNATURE commands
    LLVM_PROFILE_FILE="$PWD/answer.profraw" "$exe" > result
    printf '42\n' | cmp - result
    test -s answer.profraw

    # Repeat the compiler-rt check after the wrapper chooses its own
    # resource directory. On Arm, force a call to the atomic helper.
    "$CC" ${cpu} ${../native/check-builtins.c} -o builtins
    otool -l builtins > commands
    grep -q LC_CODE_SIGNATURE commands
    ./builtins
  '';
}
