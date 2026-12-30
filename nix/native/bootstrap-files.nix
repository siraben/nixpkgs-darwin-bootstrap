# This is the interface accepted by pkgs/stdenv/darwin. The payload
# already lives in the store, so "unpacking" only makes a link.
{
  stage1,
  tools,
  packages,
  target ? stage1.stdenv.hostPlatform,
}:
let
  inherit (stage1) stdenv;
  inherit (packages)
    seed-llvm
    seed-apple-sdk
    seed-sigtool
    seed-compiler-rt
    seed-runtimes
    ;
  # The file tools link to the programs in their individual outputs.
  # Follow those links when checking what has to travel with the seed.
  fileTools = [ tools ] ++ tools.inputs;
in
{
  bootstrapTools = stdenv.mkDerivation {
    name = "darwin-seed-bootstrap-tools";
    inherit tools;
    allowedRequisites = [
      "out"
      seed-llvm
      seed-sigtool
      seed-compiler-rt
      seed-runtimes
    ]
    ++ fileTools;
    arch = target.darwinArch;
    llvm = seed-llvm;
    signer = seed-sigtool;
    compilerRT = seed-compiler-rt;
    runtimes = seed-runtimes;
    SDKROOT = seed-apple-sdk.sdkroot;
    sdkVersion = seed-apple-sdk.version;
    MACOSX_DEPLOYMENT_TARGET = target.darwinMinVersion;
    binLinks = ./bin-links.sh;
    buildCommand = ''
      source ${./bundle.sh}
      source ${./check-bin-links.sh}
    '';
  };

  unpack = stdenv.mkDerivation {
    name = "darwin-seed-bootstrap-unpack";
    arch = target.darwinArch;
    allowedRequisites = fileTools;
    buildCommand = ''
      mkdir -p "$out/bin"
      ln -s ${tools}/bin/{bash,ln} "$out/bin/"
      cat > "$out/bootstrap-tools-unpack.sh" << 'EOS'
      set -eu
      test -x "$1/bin/clang"
      ln -s "$1" "$out"
      EOS
    '';
  };
}
