# Use the first Clang for both targets. Configure runs the target's
# programs on the build Mac, starting with a full Bash.
{
  nixpkgs,
  stage1,
  seed,
  target,
  compilerRT,
}:
let
  inherit (seed) seed-llvm seed-apple-sdk seed-build-tools;
  inherit (target) darwinArch;
  inherit (stage1) stdenv;
  source = stage1.seed.bash;
  build =
    attrs:
    stdenv.mkDerivation (
      attrs
      // {
        inherit compilerRT darwinArch;
        triple = "${target.parsed.cpu.name}-apple-darwin";
        llvm = seed-llvm;
        SDKROOT = seed-apple-sdk.sdkroot;
        MACOSX_DEPLOYMENT_TARGET = target.darwinMinVersion;
        allowedReferences = attrs.allowedReferences or [ ];
        buildCommand = ''
          export PATH="${seed-llvm}/bin:${seed-build-tools}/bin"
          source ${./tools.sh}
          ${attrs.buildCommand}
        '';
      }
    );
  bash = build {
    pname = "darwin-seed-bash-${darwinArch}";
    version = "5.3.${toString (builtins.length source.releases)}";
    inherit (source) src releases pipeSize;
    buildCommand = "source ${./bash.sh}";
  };
  allocate = build {
    pname = "darwin-seed-codesign-allocate-${darwinArch}";
    inherit (seed.seed-as) src version;
    buildCommand = "source ${./codesign-allocate.sh}";
  };
  gnu = import ./gnu.nix {
    inherit
      nixpkgs
      seed
      target
      build
      bash
      ;
  };
in
{
  inherit bash;
  inherit (gnu) coreutils xz;

  files = stdenv.mkDerivation {
    name = "darwin-seed-tools-${darwinArch}";
    inherit darwinArch;
    inputs = [
      bash
      allocate
    ]
    ++ builtins.attrValues gnu;
    llvm = seed-llvm;
    buildCommand = "source ${./gnu-tools.sh}";
  };

  sigtool = build {
    name = "darwin-seed-sigtool-${darwinArch}";
    inherit (seed.seed-sigtool) buildCommand;
  };
}
