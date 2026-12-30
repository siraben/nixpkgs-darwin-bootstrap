# The Intel seed builds Clang with both Darwin targets. Run its arm64
# output tests on Apple silicon, where the build tools run under Rosetta.
{ nixpkgs, seed }:
let
  lib = import (nixpkgs + "/lib");
  early = import ../darwin-seed-stage1.nix { inherit nixpkgs; };
  target = lib.systems.elaborate "aarch64-darwin";
  tools = import ./tools.nix {
    inherit (early) stdenv;
    inherit seed target;
    compilerRT = runtime.compiler-rt;
  };
  gnu = import ./gnu.nix {
    inherit nixpkgs seed target;
    inherit (tools) build bash;
  };
  runtime = import ./runtimes.nix {
    inherit (early) stdenv;
    inherit target;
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
  files = early.stdenv.mkDerivation {
    name = "darwin-seed-tools-arm64";
    inputs = [ tools.bash ] ++ builtins.attrValues gnu;
    llvm = seed.seed-llvm;
    buildCommand = "source ${./gnu-tools.sh}";
  };
  packages = {
    inherit (seed) seed-sdk-source seed-apple-sdk;
    seed-libcxx-headers = import ../darwin-sdk/libcxx.nix {
      stage1 = early;
      inherit (seed.seed-sdk-source) reader;
      version = "27.0";
    };
    seed-bash = tools.bash;
    seed-coreutils = gnu.coreutils;
    seed-xz = gnu.xz;
    seed-file-tools = files;
    seed-sigtool = tools.sigtool;
    seed-llvm = llvm;
    seed-compiler-rt = runtime.compiler-rt;
    seed-runtimes = runtime.runtimes;
  };
  bootstrapFiles = import ./bootstrap-files.nix {
    inherit target packages;
    tools = files;
    stage1 = early;
  };
in
packages
// {
  seed-bootstrap-tools = bootstrapFiles.bootstrapTools;
  seed-bootstrap-unpack = bootstrapFiles.unpack;
}
