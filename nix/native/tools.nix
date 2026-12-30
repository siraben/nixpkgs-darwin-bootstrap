# The seed's Clang can target arm64 before we have an arm64 compiler.
# Configure tests run on the build Mac, including those for the new shell.
{
  stdenv,
  seed,
  target,
  compilerRT,
}:
let
  inherit (seed) seed-llvm seed-apple-sdk;
  inherit (seed.seed-bootstrap-tools) tools;
  inherit (import ../stage0 { }) bash;
  build =
    attrs:
    stdenv.mkDerivation (
      attrs
      // {
        inherit compilerRT;
        inherit (target) darwinArch;
        llvm = seed-llvm;
        SDKROOT = seed-apple-sdk.sdkroot;
        MACOSX_DEPLOYMENT_TARGET = target.darwinMinVersion;
        allowedReferences = attrs.allowedReferences or [ ];
        buildCommand = ''
          export PATH="${seed-llvm}/bin:${tools}/bin"
          source ${./tools.sh}
          ${attrs.buildCommand}
        '';
      }
    );
in
{
  inherit build;
  bash = build {
    pname = "darwin-seed-bash-${target.darwinArch}";
    version = "5.3.${toString (builtins.length bash.releases)}";
    inherit (bash) src releases;
    buildCommand = "source ${./bash.sh}";
  };

  sigtool = build {
    name = "darwin-seed-sigtool-${target.darwinArch}";
    inherit (seed.seed-sigtool) buildCommand;
  };
}
