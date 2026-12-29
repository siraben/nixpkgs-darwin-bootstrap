{
  apple-sdk,
  darwinBuildTools,
  gcc46Version,
  gcc46-all-gcc,
  gcc46-macho-libgcc,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-cxx" { } ''
  ${import ../scripts/darwin/gcc-tools.nix gcc46-all-gcc}
  export MAKE="$tools/make" BOOT_GCC46_JOBS="''${NIX_BUILD_CORES:-1}"
  export AR="$tools/cctools/ar" RANLIB="$tools/cctools/ranlib" NM="$tools/cctools/nm"
  export AS=${darwinBuildTools.target}/bin/as LD=${darwinBuildTools.target}/bin/ld
  export STRIP="$tools/cctools/strip"
  "$tools/bash" ${../scripts/gcc-4.6/cxx.sh} \
    ${gcc46-all-gcc}/share/darwin-bootstrap/work/src \
    ${gcc46-macho-libgcc} \
    "$tools/tinycc/include/tcc-darwin-bootstrap" \
    ${gcc46Version} \
    ${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
    ${../../scripts/build-gcc46-libstdcxx.sh} \
    ${../scripts/gcc-4.6/macho-driver.sh}
''
