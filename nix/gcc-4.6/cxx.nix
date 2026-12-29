{
  apple-sdk,
  darwinBuildTools,
  gcc46Version,
  gcc46-all-gcc,
  gccTools,
  tinycc-darwin-cc,
  gcc46-macho-libgcc,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-cxx" { } ''
  ${gccTools}
  export BOOT_GCC46_JOBS="''${NIX_BUILD_CORES:-1}"
  export AR="$cctools/ar" RANLIB="$cctools/ranlib" NM="$cctools/nm"
  export AS=${darwinBuildTools.target}/bin/as LD=${darwinBuildTools.target}/bin/ld
  export STRIP="$cctools/strip"
  "$CONFIG_SHELL" ${../scripts/gcc-4.6/cxx.sh} \
    ${gcc46-all-gcc}/share/darwin-bootstrap/work/src \
    ${gcc46-macho-libgcc} \
    "${tinycc-darwin-cc}/include/tcc-darwin-bootstrap" \
    ${gcc46Version} \
    ${apple-sdk}/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk \
    ${../../scripts/build-gcc46-libstdcxx.sh} \
    ${../scripts/gcc-4.6/macho-driver.sh}
''
