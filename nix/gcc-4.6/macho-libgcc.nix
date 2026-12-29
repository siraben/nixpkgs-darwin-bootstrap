# The Nixpkgs-backed chain switches from ELF objects to Mach-O here.
# GCC is unchanged. Only its target binary tools and libraries change.
{
  darwinBuildTools,
  gcc46Version,
  gcc46-all-gcc,
  gccTools,
  tinycc-darwin-cc,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-macho-libgcc" { } ''
  ${gccTools}
  export BOOT_GCC46_JOBS="''${NIX_BUILD_CORES:-1}"
  export AR="$cctools/ar" NM="$cctools/nm" RANLIB="$cctools/ranlib"
  export AS=${darwinBuildTools.target}/bin/as
  export LD=${darwinBuildTools.target}/bin/ld
  "$CONFIG_SHELL" ${root + "/scripts/gcc-4.6/libgcc.sh"} \
    macho ${gcc46-all-gcc} "${tinycc-darwin-cc}" "$out" ${gcc46Version}
''
