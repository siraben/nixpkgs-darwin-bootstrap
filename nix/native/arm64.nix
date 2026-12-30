# The Intel seed builds Clang with both Darwin targets. Run its arm64
# output tests on Apple silicon, where the build tools run under Rosetta.
{ nixpkgs, seed }:
let
  lib = import (nixpkgs + "/lib");
  early = import ../darwin-seed-stage1.nix { inherit nixpkgs; };
  runtime = import ./runtimes.nix {
    inherit (early) stdenv;
    target = lib.systems.elaborate "aarch64-darwin";
    sdk = seed.seed-apple-sdk;
    llvmSource = seed.seed-llvm-source;
    llvm = seed.seed-llvm;
    cmake = seed.seed-cmake;
    python = seed.seed-python;
    uname = seed.seed-uname;
  };
  # LLVM builds TableGen for the new machine and runs it immediately.
  # These executables and the resulting compiler link to the arm64 libc++.
  llvm = runtime.buildWithClang {
    pname = "llvm-arm64";
    script = ./llvm.sh;
    extra = [
      seed.seed-python
      seed.seed-uname
    ];
    env = {
      compilerRT = runtime.compiler-rt;
      cxxRuntime = runtime.runtimes;
    };
  };
in
{
  seed-llvm = llvm;
  seed-compiler-rt = runtime.compiler-rt;
  seed-runtimes = runtime.runtimes;
}
