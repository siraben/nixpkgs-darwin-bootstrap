{
  apple-sdk,
  cctools,
  darwin,
  gccLatestVersion,
  perl,
  gnupatch,
  bootstrap-gnumake,
  gcc-latest-source,
  gcc10,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gccLatestVersion}" {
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
  # pex must use fork/exec. The staged headers do not provide spawn.h.
  export ac_cv_func_posix_spawn=no
  export ac_cv_func_posix_spawnp=no
  # Supply this compiler's C++ headers and runtime to the next stage.
  export GCC_MODERN_BUILD_TARGET_LIBS=1
  export BOOTSTRAP_JOBS=$NIX_BUILD_CORES
  export BOOTSTRAP_MAKE=${bootstrap-gnumake}/bin/make
  "$BASH" ${root + "/scripts/gcc-modern/bootstrap-gcc.sh"} \
    ${gcc-latest-source} \
    ${gcc10} \
    ${bootstrap-gnumake} \
    ${root + "/scripts/gcc-modern/driver.sh"} \
    ${cctools} \
    "$out" \
    ${gccLatestVersion} \
    gcc-latest
''
