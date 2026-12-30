# The first Nixpkgs stdenv uses TinyCC. Its tools assemble, link and
# sign the first Mach-O compiler. GCC 4.6 can then build GCC 10 in C++.
{
  nixpkgs,
  seedTag ? "",
}:
let
  pin = { inherit nixpkgs; };
  stage1 = import ./darwin-seed-stage1.nix { inherit nixpkgs seedTag; };
  source = import ./darwin-sdk (pin // { inherit stage1; });
  sdk = import ./darwin-sdk/prepare.nix (pin // { inherit source stage1; });
  assembler = import ./macho/assembler.nix { inherit stage1; };
  linker = import ./macho/linker.nix { inherit stage1; };
  nm = import ./macho/nm.nix { inherit assembler stage1; };
  inherit (stage1) bzip2;
  xz = import ./xz { inherit stage1; };
  findutils = import ./findutils { inherit stage1; };
  tools = {
    inherit
      stage1
      assembler
      linker
      nm
      sdk
      ;
  };
  gcc46 = import ./macho/gcc46.nix tools;
  sources = import ./sources.nix;
  gcc10Source = import ./macho/gcc-source.nix {
    inherit stage1;
    version = sources.gcc10Version;
    archive = sources.gcc10Tarball;
  };
  gcc10 = import ./macho/gcc10.nix (
    tools
    // {
      inherit findutils;
      compiler = gcc46.compiler;
      source = gcc10Source;
    }
  );
  uname = import ./uname { inherit stage1; };
  llvmSource = import ./native/llvm-source.nix { inherit stage1; };
  native = import ./native (
    tools
    // {
      inherit
        findutils
        gcc10
        llvmSource
        uname
        xz
        ;
    }
  );
  packages = {
    seed-tinycc-stdenv = stage1.stdenv;
    seed-bzip2 = bzip2;
    seed-response-params = stage1.expand-response-params;
    seed-findutils = findutils;
    seed-jq = import ./jq { inherit stage1; };
    seed-patch = import ./gnupatch/seed.nix { inherit stage1; };
    seed-coreutils-extra = import ./coreutils/extra { inherit stage1; };
    seed-uname = uname;
    seed-xz = xz;
    seed-tar = import ./tar { inherit stage1 bzip2 xz; };
    seed-as = assembler;
    seed-nm = nm;
    seed-ld = linker;
    seed-sigtool = import ./macho/sigtool.nix { inherit nixpkgs stage1; };
    seed-libgcc = gcc46.runtime;
    seed-gcc46 = gcc46.compiler;
    seed-gcc10-source = gcc10Source;
    seed-gcc10 = gcc10;
    seed-python = native.python;
    seed-cmake = native.cmake;
    seed-llvm-source = llvmSource;
    seed-llvm = native.llvm;
    seed-compiler-rt = native.compiler-rt;
    seed-build-tools = wrapped.tools;
    seed-bash = programs.bash;
    seed-coreutils = programs.coreutils;
    seed-file-tools = programs.files;
    seed-runtimes = native.runtimes;
    seed-sdk-source = source;
    seed-libcxx-headers = import ./darwin-sdk/libcxx.nix {
      inherit stage1;
      inherit (source) reader;
    };
    seed-apple-sdk = sdk;
  };
  wrapped = import ./macho/native-stdenv.nix { inherit nixpkgs stage1 packages; };
  programs = import ./native/tools.nix {
    inherit nixpkgs stage1;
    seed = packages;
    target = stage1.stdenv.hostPlatform;
    compilerRT = native.compiler-rt;
  };
  bootstrapFiles = import ./native/bootstrap-files.nix {
    inherit stage1 packages;
    tools = programs.files;
  };
in
packages
// {
  seed-bootstrap-tools = bootstrapFiles.bootstrapTools;
  seed-bootstrap-unpack = bootstrapFiles.unpack;
  seed-wrapper-check = wrapped.check;
  seed-which = import ./macho/which.nix {
    inherit nixpkgs;
    inherit (wrapped) stdenv;
  };
}
