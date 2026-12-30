# Build C, C++ and their runtimes with the preceding compiler. For the
# same-version rebuild, use the separately built arithmetic libraries.
{
  apple-sdk,
  boot-patch,
  cctools-ar,
  darwinBuildTools,
  gccTools,
  lib,
  root,
  runCommand,
  ...
}:
{
  version,
  source,
  compiler,
  label,
  libraries ? null,
}:
let
  strict = libraries != null;
  archive = if label == "gcc10" then "${darwinBuildTools.tools}/cctools" else "${cctools-ar}/bin";
  patches = builtins.path {
    path = root + "/patches/gcc-modern";
    name = "gcc-${version}-patches";
    filter =
      path: type:
      type == "directory"
      || lib.hasPrefix "gcc-${version}-" (baseNameOf path)
      || baseNameOf path == "prerequisites.patch"
      || (label == "gcc10" && baseNameOf path == "darwin-unwind.patch");
  };
in
runCommand "gcc-${version}${lib.optionalString strict "-strict"}"
  (
    {
      __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
      BOOT_PATCH = "${boot-patch}/bin/boot-patch";
      GCC_MODERN_SDK_PATH = "${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk";
      GCC_MODERN_AS = "${darwinBuildTools.target}/bin/as";
      GCC_MODERN_LD = "${darwinBuildTools.target}/bin/ld";
      GCC_MODERN_SOURCE_PATCHES = patches;
    }
    // lib.optionalAttrs (label == "gcc10") {
      GCC_MODERN_PREPARED_SYSROOT = root + "/bootstrap/headers/gcc-modern-sysroot";
    }
  )
  ''
    ${gccTools}
    ${import ../cctools/use.nix archive}
    export SDKROOT=$GCC_MODERN_SDK_PATH
    export BOOTSTRAP_JOBS=$NIX_BUILD_CORES
    ${lib.optionalString strict ''
      export GCC_MODERN_EXTERNAL_GMP=${libraries.gmp}
      export GCC_MODERN_EXTERNAL_MPFR=${libraries.mpfr}
      export GCC_MODERN_EXTERNAL_MPC=${libraries.mpc}
      export GCC_MODERN_EXTERNAL_ISL=${libraries.isl}
    ''}
    "$CONFIG_SHELL" ${root + "/scripts/gcc-modern/bootstrap-gcc.sh"} \
      ${source} ${compiler} ${root + "/scripts/gcc-modern/driver"} \
      "$cctools" "$out" ${version} ${label}
  ''
