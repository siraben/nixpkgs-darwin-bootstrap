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
  runtimeFor =
    compiler:
    import ./runtimes.nix {
      inherit (early) stdenv;
      inherit target;
      sdk = seed.seed-apple-sdk;
      llvmSource = seed.seed-llvm-source;
      llvm = compiler;
      cmake = seed.seed-cmake;
      python = seed.seed-python;
      uname = seed.seed-uname;
    };
  runtime = runtimeFor seed.seed-llvm;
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

  # Once Clang runs on Arm, ask it to rebuild its own runtime libraries.
  # Keep the comparison separate from the tools we pass to Nixpkgs.
  seed-runtime-check =
    let
      native = runtimeFor llvm;
    in
    assert native.compiler-rt.drvPath != runtime.compiler-rt.drvPath;
    assert native.runtimes.drvPath != runtime.runtimes.drvPath;
    early.stdenv.mkDerivation {
      name = "darwin-seed-runtime-check";
      allowedReferences = [ ];
      buildCommand = ''
        for archive in libclang_rt.osx.a libclang_rt.profile_osx.a; do
            cmp ${runtime.compiler-rt}/lib/darwin/"$archive" ${native.compiler-rt}/lib/darwin/"$archive"
        done
        cmp ${runtime.runtimes}/lib/libc++experimental.a ${native.runtimes}/lib/libc++experimental.a

        # Each dylib names its own store directory in the load commands.
        # Compare the sections and symbols, which are independent of that name.
        dump() (
            cd "$1/lib"
            ${llvm}/bin/llvm-objdump --full-contents --syms libc++.1.dylib libunwind.1.dylib
        )
        dump ${runtime.runtimes} > cross
        dump ${native.runtimes} > native
        test "$(grep -c '^Contents of section __TEXT,__text:' native)" = 2
        cmp cross native
        grep 'file format mach-o arm64$' native > "$out"
      '';
    };
}
