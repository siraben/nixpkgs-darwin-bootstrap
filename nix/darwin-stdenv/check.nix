# The wrappers must find the tools, SDK and runtime. Stage 1 supplies
# our libc++. The rebuilt compilers use Apple's interface stubs.
{
  stdenv,
  name,
  libiconv ? null,
  libcxx ? "/usr/lib/libc++.1.dylib",
}:
let
  # The fixup hook tolerates files that strip cannot read. Ask each
  # rebuilt strip to process the previous stage's libiconv directly.
  checkStrip =
    if libiconv == null then
      ""
    else
      ''
        "$STRIP" -S -o stripped.dylib "${libiconv.out}/lib/libiconv.2.dylib"
        otool -l stripped.dylib > commands
        grep -q LC_REEXPORT_DYLIB commands
        grep -Fq "${libiconv.out}/lib/libcharset.1.dylib" commands
        grep -q LC_CODE_SIGNATURE commands
        "$CC" ${./check-reexport.c} -o check-reexport
        ./check-reexport
      '';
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
    int initial_value(void) { return CFBooleanGetValue(kCFBooleanTrue) ? 40 : 0; }
    EOF_C
    # Put LLVM bitcode and a native Objective-C object in one archive.
    # The archiver must index both and the linker must compile the bitcode.
    printf '%s\n' '-flto -c "framework call.c" -o answer.o' > args
    "$CC" @args
    # No undefined symbol asks the linker to load a category. -ObjC
    # must find it in the archive and keep it through dead stripping.
    cat > category.h << 'EOF_H'
    #import <Foundation/Foundation.h>
    @interface NSNumber (Bootstrap)
    - (int)bootstrapAnswer;
    @end
    EOF_H
    cat > category.m << 'EOF_M'
    #import "category.h"
    @implementation NSNumber (Bootstrap)
    - (int)bootstrapAnswer { return self.intValue + 2; }
    @end
    EOF_M
    "$CC" -fobjc-arc -c category.m -o category.o
    "$AR" rcs libanswer.a answer.o category.o

    cat > client.mm << 'EOF_CXX'
    #import "category.h"
    #include <iostream>
    extern "C" int initial_value(void);
    int main()
    {
        @autoreleasepool {
            NSNumber *number = @(initial_value());
            if (![number respondsToSelector:@selector(bootstrapAnswer)]) {
                std::cerr << "linker dropped the NSNumber category" << std::endl;
                return 1;
            }
            int (^answer)(void) = ^{ return [number bootstrapAnswer]; };
            std::cout << answer() << std::endl;
        }
    }
    EOF_CXX
    mkdir -p "$out/bin"
    exe="$out/bin/answer"
    "$CXX" -std=c++17 -fobjc-arc -fblocks -fprofile-instr-generate client.mm \
        -Wl,-ObjC,-dead_strip libanswer.a -framework Foundation -framework CoreFoundation -o "$exe"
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
  ''
  + checkStrip;
}
