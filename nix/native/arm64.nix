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
in
{
  seed-compiler-rt = runtime.compiler-rt;
  seed-runtimes = runtime.runtimes;
}
