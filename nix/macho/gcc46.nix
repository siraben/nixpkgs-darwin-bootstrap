# Reuse the front ends built with TinyCC. GCC writes Darwin assembly.
# The first native runtime and the next C++ compiler use the same seed
# binary tools, bootstrap headers and static libraries.
{
  stage1,
  assembler,
  linker,
  nm,
  sdk,
}:
let
  seed = import ../stage0 { system = "x86_64-darwin"; };
  gcc = "${seed.gcc46-frontends}/gcc46-all-gcc";
  tcc = "${seed.cc}/tcc-darwin-cc-root";
  version = (import ../sources.nix).gcc46Version;

  tools = ''
    export BOOT_GCC46_JOBS="$NIX_BUILD_CORES" CONFIG_SHELL="$BASH" SHELL="$BASH"
    export MAKE="$(type -P make)" AS=${assembler}/bin/as LD=${linker}/bin/ld
    export NM=${nm}/bin/nm STRIP=false BOOT_PATCH=${seed.tools}/bin/boot-patch
  '';

  runtime = stage1.stdenv.mkDerivation {
    name = "darwin-seed-libgcc-${version}";
    buildCommand = ''
      ${tools}
      "$BASH" ${../../scripts/build-gcc46-libgcc.sh} \
          macho ${gcc} ${tcc} "$out" ${version} ${../patches/gcc-modern/darwin-unwind.patch}
    '';
  };

  compiler = stage1.stdenv.mkDerivation {
    name = "darwin-seed-gcc-${version}";
    buildCommand = ''
      ${tools}
      "$BASH" ${../scripts/gcc-4.6/cxx.sh} \
          ${gcc}/share/darwin-bootstrap/work/src \
          ${runtime} ${tcc}/include/tcc-darwin-bootstrap ${version} ${sdk.sdkroot} \
          ${../../scripts/build-gcc46-libstdcxx.sh} ${../scripts/gcc-4.6/macho-driver.sh}
      source ${./check-runtime.sh}
    '';
  };
in
{
  inherit runtime compiler;
}
