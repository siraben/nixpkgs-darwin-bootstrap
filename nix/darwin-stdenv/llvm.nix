# Each LLVM component normally has a separate store copy of part of
# the release. Do that selection when unpacking the consumer instead.
# The same project can then be built twice from one checked archive.
{
  lib,
  llvm,
  firstBuild,
  arm64,
}:
let
  source = llvm.callPackage ({ monorepoSrc }: monorepoSrc) { };
  runtimes = [
    "compiler-rt-no-libc"
    "compiler-rt-libc"
  ];
  projects = [
    "tblgen"
    "libllvm"
    "libclang"
  ]
  ++ lib.optionals firstBuild runtimes;
  runtimePatches = [ ./compiler-rt-types.patch ] ++ lib.optional arm64 ../native/arm64-atomics.patch;

  # Stage 2 only needs the Intel and Arm backends. Stage 3 rebuilds
  # the compiler with all the targets selected by Nixpkgs.
  targets =
    name: old:
    lib.optionalAttrs (firstBuild && name == "libllvm") {
      cmakeFlags = old.cmakeFlags ++ [ (lib.cmakeFeature "LLVM_TARGETS_TO_BUILD" "X86;AArch64") ];
    };

  # The Nixpkgs scripts choose the projects and place Polly under llvm/tools.
  # Preserve store timestamps for the SOURCE_DATE_EPOCH hook.
  copy = builtins.replaceStrings [ "cp -r " ] [ "cp -r --preserve=timestamps " ];
  unpack =
    name: package:
    package.overrideAttrs (
      old:
      targets name old
      // {
        src = source;
        patches = (old.patches or [ ]) ++ lib.optionals (builtins.elem name runtimes) runtimePatches;
        unpackPhase = ''
          runHook preUnpack
          (
            out="$PWD/${source.name}"
            ${copy old.src.buildCommand}
          )
          chmod -R u+w -- "$sourceRoot"
          runHook postUnpack
        '';
      }
    );
in
llvm.overrideScope (_: previous: lib.genAttrs projects (name: unpack name previous.${name}))
