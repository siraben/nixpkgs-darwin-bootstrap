{
  gcc46Version,
  gcc46-all-gcc,
  root,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-libgcc" {
  __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
} ''
  tools=${gcc46-all-gcc}/share/darwin-bootstrap/signed-build-tools
  export PATH="$tools:$PATH" MAKE="$tools/make" NM="$tools/cctools/nm"
  export CODESIGN_ALLOCATE="$tools/cctools/codesign_allocate"
  export RANLIB=${../../scripts/boot-ranlib}
  "$BASH" ${root + "/scripts/gcc-4.6/libgcc.sh"} \
    ${gcc46-all-gcc} \
    "$tools/tinycc" \
    ${root + "/scripts/gcc-4.6/bootstrap-as.c"} \
    ${root + "/scripts/gcc-4.6/xgcc-wrapper.sh"} \
    "$out" ${gcc46Version}
''
