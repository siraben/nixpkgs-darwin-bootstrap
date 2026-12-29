# Build the C++ front end with the chain's GCC 4.6 C compiler.
# Nixpkgs supplies the SDK, Mach-O assembler and an object-only link
# driver. Keep recompilation as the default. The previous C-only stage
# used TinyCC with a different configuration and generated headers.
{
  apple-sdk,
  darwin,
  gcc46Version,
  perl,
  tinycc-darwin-cc,
  gcc46-all-gcc,
  gcc46,
  findutils,
  gnutar,
  gzip,
  gnupatch,
  root,
  runCommand,
  darwinBuildTools,
  ...
}:
runCommand "gcc-${gcc46Version}-cxx"
  {
    nativeBuildInputs = [
      perl
      findutils
      gnutar
      gzip
    ];
    __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
  }
  ''
    ${import ../scripts/darwin/gcc-tools.nix gcc46-all-gcc}
    GNUPATCH=${gnupatch}/bin/patch \
      GCC46_SIGN_TOOLS=${../../scripts/sign-bootstrap-tools.sh} \
      GCC46_CXX_MPC_PATCH=${root + "/patches/gcc-4.6.4-mpc-assume-mpfr.patch"} \
      GCC46_BOOTSTRAP_OBJECT_FORMAT=macho \
      BOOTSTRAP_JOBS=$NIX_BUILD_CORES \
      GCC46_CXX_MAIN_JOBS=$NIX_BUILD_CORES \
      GCC46_BOOTSTRAP_AS=${darwinBuildTools.target}/bin/as \
      GCC46_BOOTSTRAP_LD=${darwinBuildTools.target}/bin/ld \
      GCC46_BOOTSTRAP_MACHO_CC=${darwinBuildTools.target}/libexec/clang \
      GCC46_CXX_SDK_PATH=${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
      GCC46_CXX_CSU_LIB=${darwin.Csu}/lib \
      GCC46_CXX_REBUILD_MACHO_PREREQS=1 \
      "$tools/bash" ${root + "/scripts/gcc-4.6/cxx.sh"} \
      ${gcc46-all-gcc} \
      ${gcc46} \
      ${tinycc-darwin-cc} \
      "$tools/cctools" \
      "$out" \
      ${gcc46Version}
  ''
