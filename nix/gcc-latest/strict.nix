{
  apple-sdk,
  gcc46-all-gcc,
  darwinBuildTools,
  gccLatestVersion,
  perl,
  boot-patch,
  bootstrap-gmp,
  bootstrap-mpfr,
  bootstrap-mpc,
  bootstrap-isl,
  gcc-latest-source,
  gcc-latest,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gccLatestVersion}-strict"
  {
    nativeBuildInputs = [ perl ];
    __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
  }
  ''
    ${import ../scripts/darwin/gcc-tools.nix gcc46-all-gcc}
    export GCC_MODERN_SDK_PATH=${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk
    export GCC_MODERN_PREPARED_SYSROOT=${root + "/bootstrap/headers/gcc-modern-sysroot"}
    export GCC_MODERN_SOURCE_PATCHES=${root + "/patches/gcc-modern"}
    export BOOT_PATCH=${boot-patch}/bin/boot-patch
    export GCC_MODERN_EXTERNAL_GMP=${bootstrap-gmp}
    export GCC_MODERN_EXTERNAL_MPFR=${bootstrap-mpfr}
    export GCC_MODERN_EXTERNAL_MPC=${bootstrap-mpc}
    export GCC_MODERN_EXTERNAL_ISL=${bootstrap-isl}
    export GCC_MODERN_LD=${darwinBuildTools.target}/bin/ld
    export GCC_MODERN_AS=${darwinBuildTools.target}/bin/as
    export SDKROOT=$GCC_MODERN_SDK_PATH
    export GCC_MODERN_TARGETS=all-gcc
    export GCC_MODERN_COMPILER_ONLY=1
    # pex must use fork/exec. The staged headers do not provide spawn.h.
    export ac_cv_func_posix_spawn=no
    export ac_cv_func_posix_spawnp=no
    export BOOTSTRAP_JOBS=$NIX_BUILD_CORES
    "$tools/bash" ${root + "/scripts/gcc-modern/bootstrap-gcc.sh"} \
      ${gcc-latest-source} \
      ${gcc-latest} \
      ${root + "/scripts/gcc-modern/driver.sh"} \
      "$tools/cctools" \
      "$out" \
      ${gccLatestVersion} \
      gcc-latest
  ''
