{
  apple-sdk,
  cctools,
  darwin,
  gcc10Version,
  perl,
  gnupatch,
  bootstrap-gnumake,
  gcc10-source,
  gcc46-cxx,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc10Version}" {
  nativeBuildInputs = [ perl ];
  __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
} ''
  export GCC_MODERN_SDK_PATH=${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
  export GCC_MODERN_PREPARED_SYSROOT=${root + "/bootstrap/headers/gcc-modern-sysroot"}
  export GCC_MODERN_SOURCE_PATCHES=${root + "/patches/gcc-modern"}
  export GNUPATCH=${gnupatch}/bin/patch
  export GCC_MODERN_LD=${darwin.binutils-unwrapped}/bin/ld
  export GCC_MODERN_AS=${darwin.binutils-unwrapped}/bin/as
  export SDKROOT=$GCC_MODERN_SDK_PATH
  export GCC_MODERN_TARGETS=all-gcc
  export GCC_MODERN_COMPILER_ONLY=1
  # Supply this compiler's C++ headers and runtime to the next stage.
  export GCC_MODERN_BUILD_TARGET_LIBS=1
  export BOOTSTRAP_JOBS=$NIX_BUILD_CORES
  export BOOTSTRAP_MAKE=${bootstrap-gnumake}/bin/make
  "$BASH" ${root + "/scripts/gcc-modern/bootstrap-gcc.sh"} \
    ${gcc10-source} \
    ${gcc46-cxx} \
    ${bootstrap-gnumake} \
    ${root + "/scripts/gcc-modern/driver.sh"} \
    ${cctools} \
    "$out" \
    ${gcc10Version} \
    gcc10
''
