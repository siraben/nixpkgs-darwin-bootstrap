# The Intel graph starts with the same seed and scripts as build.sh.
# Nixpkgs supplies the SDK and binary tools for the Mach-O handoff.
{
  apple-sdk,
  cctools,
  darwin,
  gcc,
  gcc_latest,
  gnumake,
  lib,
  perl,
  runCommand,
  stdenv,
  seedTag ? "",
}:
let
  inherit (stdenv) hostPlatform;
  supportedSystems = [ "x86_64-darwin" ];
  root = ./.;
  sources = import ./sources.nix;
  stages = import ./stage0/intel-packages.nix { inherit seedTag; };

  # Each recipe declares the subset of these inputs it uses. Keep the
  # compiler that builds Hello for comparison outside the bootstrap.
  call = path: import path (context // packages);
  context = sources // {
    inherit
      apple-sdk
      cctools
      darwin
      gnumake
      hostPlatform
      lib
      perl
      root
      runCommand
      stdenv
      ;
    darwinBuildTools = import ./scripts/darwin/signed-tools.nix {
      inherit
        runCommand
        cctools
        darwin
        stdenv
        ;
    };
    gccTools = call ./scripts/darwin/gcc-tools.nix;
  };
  modernCompiler = call ./gcc-modern;
  gccSource = import ./gcc-source.nix;
  modernSource =
    version: tarball:
    gccSource version [
      tarball
      sources.gccModernGmpTarball
      sources.gccModernMpfrTarball
      sources.gccModernMpcTarball
      sources.gccModernIslTarball
    ];

  packages = stages // {
    gcc46-source = gccSource sources.gcc46Version [
      sources.gcc46Tarball
      sources.gcc46GmpTarball
      sources.gcc46MpfrTarball
      sources.gcc46MpcTarball
    ];
    gcc46-macho-libgcc = call ./gcc-4.6/macho-libgcc.nix;
    gcc46-cxx = call ./gcc-4.6/cxx.nix;

    gcc10-source = modernSource sources.gcc10Version sources.gcc10Tarball;
    gcc10 = modernCompiler {
      label = "gcc10";
      version = sources.gcc10Version;
      source = packages.gcc10-source;
      compiler = packages.gcc46-cxx;
    };
    gnupatch = call ./gnupatch;

    # Build the latest compiler once with in-tree arithmetic libraries.
    # Use it to build those libraries separately, then repeat the build.
    gcc-latest-source = modernSource sources.gccLatestVersion sources.gccLatestTarball;
    gcc-latest = modernCompiler {
      label = "gcc-latest";
      version = sources.gccLatestVersion;
      source = packages.gcc-latest-source;
      compiler = packages.gcc10;
    };
    bootstrap-gmp = call ./bootstrap-deps/gmp.nix;
    bootstrap-mpfr = call ./bootstrap-deps/mpfr.nix;
    bootstrap-mpc = call ./bootstrap-deps/mpc.nix;
    bootstrap-isl = call ./bootstrap-deps/isl.nix;
    gcc-latest-strict = modernCompiler {
      label = "gcc-latest";
      version = sources.gccLatestVersion;
      source = packages.gcc-latest-source;
      compiler = packages.gcc-latest;
      libraries = {
        gmp = packages.bootstrap-gmp;
        mpfr = packages.bootstrap-mpfr;
        mpc = packages.bootstrap-mpc;
        isl = packages.bootstrap-isl;
      };
    };
    cctools-ar = call ./cctools/ar.nix;
  };

  hello = import ./gnu-hello.nix (context // packages // { inherit gcc gcc_latest; });

  # These are independent SDK checks. Neither program builds a compiler.
  examples = import ./hello {
    inherit
      lib
      stdenv
      supportedSystems
      tests
      ;
    source = ./hello/raw-syscall-x86_64.s;
  };
  tests = import ./checks.nix (context // packages // hello // examples);
in
assert gcc_latest.version == sources.gccLatestVersion;
assert hostPlatform.system == "x86_64-darwin";
packages // examples // hello // { inherit tests; }
