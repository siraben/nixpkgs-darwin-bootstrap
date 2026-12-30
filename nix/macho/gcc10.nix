# Keep the same GCC source edits and build steps as the comparison
# build. Every tool on PATH here comes from the first Darwin stdenv.
{
  stage1,
  assembler,
  linker,
  nm,
  sdk,
  findutils,
  compiler,
  source,
}:
let
  seed = import ../stage0 { system = "x86_64-darwin"; };
  version = (import ../sources.nix).gcc10Version;
in
stage1.stdenv.mkDerivation {
  name = "darwin-seed-gcc-${version}";
  BOOT_PATCH = "${seed.tools}/bin/boot-patch";
  GCC_MODERN_SDK_PATH = sdk.sdkroot;
  GCC_MODERN_AS = "${assembler}/bin/as";
  GCC_MODERN_LD = "${linker}/bin/ld";
  GCC_MODERN_SOURCE_PATCHES = import ../gcc-modern/patches.nix {
    inherit version;
    label = "gcc10";
  };
  GCC_MODERN_THREADS = "posix";
  GCC_MODERN_PREPARED_SYSROOT = ../bootstrap/headers/gcc-modern-sysroot;
  buildCommand = ''
    export CONFIG_SHELL="$BASH" SHELL="$BASH" SDKROOT="$GCC_MODERN_SDK_PATH"
    export MAKE="$(type -P make)" BOOTSTRAP_JOBS="$NIX_BUILD_CORES"
    export BOOTSTRAP_MAKE="$MAKE" PATH="${nm}/bin:${findutils}/bin:$PATH"
    export NM=${nm}/bin/nm
    "$BASH" ${../scripts/gcc-modern/bootstrap-gcc.sh} \
        ${source} ${compiler} ${../scripts/gcc-modern/driver} "" "$out" ${version} gcc10
    source ${./check-threads.sh}

    # Keep the driver configuration. Leave the smoke test, Make logs
    # and libstdc++ build rules in the temporary directory.
    mv "$out/share/darwin-bootstrap" build-records
    mkdir "$out/share/darwin-bootstrap"
    mv build-records/{darwin.specs,sys} "$out/share/darwin-bootstrap/"
    mv "$out/include/c++/${version}/"{Makefile,stamp-*} build-records/
  '';
}
