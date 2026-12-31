# The first command in an Arm Nix build needs to be native. Cross-compile
# just the shell with the Intel Clang. Bash's generators still run on Intel.
{
  intel,
  seed,
  target,
}:
let
  inherit (seed) seed-llvm seed-apple-sdk seed-build-tools;
  source = intel.seed.bash;
  shell = intel.stdenv.mkDerivation {
    pname = "darwin-seed-build-shell-arm64";
    version = "5.3.${toString (builtins.length source.releases)}";
    inherit (source) src releases pipeSize;
    allowedReferences = [ ];
    buildTriple = "x86_64-apple-darwin";
    triple = "aarch64-apple-darwin";
    SDKROOT = seed-apple-sdk.sdkroot;
    MACOSX_DEPLOYMENT_TARGET = target.darwinMinVersion;
    buildCommand = ''
      export PATH="${seed-llvm}/bin:${seed-build-tools}/bin"
      export CC="clang -arch arm64 -isysroot $SDKROOT"
      export CC_FOR_BUILD="clang -arch x86_64 -isysroot $SDKROOT"
      export CFLAGS="-O1 -g0 -ffile-prefix-map=$PWD=." CFLAGS_FOR_BUILD="-O1 -g0"
      export AR=llvm-ar RANLIB=llvm-ranlib NM=llvm-nm LD=${seed-llvm}/bin/ld64.lld
      export SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
      source ${./bash.sh}
    '';
  };
in
intel.stdenv.override {
  name = "darwin-seed-arm64-stdenv";
  shell = "${shell}/bin/bash";
  buildPlatform = target;
  hostPlatform = target;
  targetPlatform = target;
}
