{
  gcc46Version,
  gcc46-all-gcc,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-libgcc"
  {
    __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
  }
  ''
    ${import ../scripts/darwin/gcc-tools.nix gcc46-all-gcc}
    export MAKE="$tools/make" NM="$tools/cctools/nm" BOOT_GCC46_JOBS="''${NIX_BUILD_CORES:-1}"
    export RANLIB=${../../scripts/boot-ranlib}
    "$tools/bash" ${root + "/scripts/gcc-4.6/libgcc.sh"} \
      elf ${gcc46-all-gcc} "$tools/tinycc" "$out" ${gcc46Version} \
      ${root + "/scripts/gcc-4.6/bootstrap-as.c"} \
      ${root + "/scripts/gcc-4.6/xgcc-wrapper.sh"}
  ''
