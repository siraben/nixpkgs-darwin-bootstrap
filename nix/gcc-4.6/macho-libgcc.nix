# The Nixpkgs-backed chain switches from ELF objects to Mach-O here.
# GCC is unchanged. Only its target binary tools and libraries change.
{
  darwinBuildTools,
  gcc46Version,
  gcc46-all-gcc,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-macho-libgcc" { } ''
  ${import ../scripts/darwin/gcc-tools.nix gcc46-all-gcc}
  export MAKE="$tools/make" BOOT_GCC46_JOBS="''${NIX_BUILD_CORES:-1}"
  export AR="$tools/cctools/ar" NM="$tools/cctools/nm" RANLIB="$tools/cctools/ranlib"
  export AS=${darwinBuildTools.target}/bin/as
  export LD=${darwinBuildTools.target}/bin/ld
  "$tools/bash" ${root + "/scripts/gcc-4.6/libgcc.sh"} \
    macho ${gcc46-all-gcc} "$tools/tinycc" "$out" ${gcc46Version}
''
