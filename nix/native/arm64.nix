# The Intel Clang targets both Darwin architectures. As soon as a
# recipe needs to run Arm code, ask Nix for an Apple silicon builder.
{
  nixpkgs,
  seed,
  seedTag ? "",
}:
let
  lib = import (nixpkgs + "/lib");
  intel = import ../darwin-seed-stage1.nix { inherit nixpkgs seedTag; };
  target = lib.systems.elaborate "aarch64-darwin";
  early = intel // {
    stdenv = import ./arm64-stdenv.nix { inherit intel seed target; };
  };
  tools = import ./tools.nix {
    stage1 = early;
    inherit nixpkgs seed target;
    compilerRT = runtime.compiler-rt;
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
  packages = {
    inherit (seed) seed-sdk-source seed-apple-sdk;
    seed-libcxx-headers = import ../darwin-sdk/libcxx.nix {
      stage1 = intel;
      inherit (seed.seed-sdk-source) reader;
      version = "27.0";
    };
    seed-bash = tools.bash;
    seed-coreutils = tools.coreutils;
    seed-xz = tools.xz;
    seed-file-tools = tools.files;
    seed-sigtool = tools.sigtool;
    seed-llvm = llvm;
    seed-compiler-rt = runtime.compiler-rt;
    seed-runtimes = runtime.runtimes;
  };
  bootstrapFiles = import ./bootstrap-files.nix {
    inherit target packages;
    tools = tools.files;
    stage1 = early;
  };
in
packages
// {
  seed-bootstrap-tools = bootstrapFiles.bootstrapTools;
  seed-bootstrap-unpack = bootstrapFiles.unpack;
}
