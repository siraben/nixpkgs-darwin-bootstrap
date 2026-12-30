# GCC now emits native programs. Keep using the seed shell, Make and
# archive tools, with explicit paths to the Darwin compiler and SDK.
{
  stage1,
  assembler,
  linker,
  nm,
  sdk,
  gcc10,
  llvmSource,
  findutils,
  uname,
  xz,
}:
let
  archives = import ../archives.nix;
  tools = [
    gcc10
    assembler
    linker
    nm
    findutils
    uname
  ];
  binPath = packages: builtins.concatStringsSep ":" (map (tool: "${tool}/bin") packages);
  build =
    {
      pname,
      version,
      src,
      script,
      extra ? [ ],
    }:
    stage1.stdenv.mkDerivation {
      pname = "darwin-seed-${pname}";
      inherit version src;
      buildCommand = ''
        set -eu -o pipefail
        export SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
        export SDKROOT=${sdk.sdkroot} MACOSX_DEPLOYMENT_TARGET=10.15
        export AS=${assembler}/bin/as LD=${linker}/bin/ld NM=${nm}/bin/nm
        export CC=${gcc10}/bin/gcc CXX=${gcc10}/bin/g++
        export CFLAGS="-O1 -g0" CXXFLAGS="-O0 -g0"
        export PATH="${binPath (extra ++ tools)}:$PATH"
        export MAKE="$(type -P make)"
        source ${script}
      '';
    };
  python = build rec {
    pname = "python";
    version = "3.11.18";
    src = archives."Python-${version}.tar.xz";
    script = ./python.sh;
    extra = [ xz ];
  };

  cmake = build rec {
    pname = "cmake";
    version = "4.1.6";
    src = archives."cmake-${version}.tar.gz";
    script = ./cmake.sh;
  };

  llvm = build {
    pname = "llvm";
    inherit (llvmSource) version;
    src = llvmSource;
    script = ./llvm.sh;
    extra = [
      cmake
      python
    ];
  };

  # From here on, compile assembly with Clang and link Mach-O with LLD.
  # The SDK describes libSystem. It supplies no programs on PATH.
  clangTools = [
    llvm
    cmake
  ];
  buildRuntime =
    {
      pname,
      script,
      extra ? [ ],
      env ? { },
    }:
    stage1.stdenv.mkDerivation (
      env
      // {
        pname = "darwin-seed-${pname}";
        inherit (llvmSource) version;
        src = llvmSource;
        buildCommand = ''
          set -eu -o pipefail
          export SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
          export SDKROOT=${sdk.sdkroot}
          export MACOSX_DEPLOYMENT_TARGET=${stage1.stdenv.hostPlatform.darwinMinVersion}
          export PATH="${binPath (clangTools ++ extra)}:$PATH"
          export CC=${llvm}/bin/clang CXX=${llvm}/bin/clang++
          export AR=${llvm}/bin/llvm-ar RANLIB=${llvm}/bin/llvm-ranlib
          export LD=${llvm}/bin/ld64.lld NM=${llvm}/bin/llvm-nm
          source ${script}
        '';
      }
    );
  compiler-rt = buildRuntime {
    pname = "compiler-rt";
    script = ./compiler-rt.sh;
  };
  runtimes = buildRuntime {
    pname = "runtimes";
    script = ./runtimes.sh;
    extra = [
      python
      uname
    ];
    env.compilerRT = compiler-rt;
  };
in
{
  inherit
    cmake
    python
    llvm
    compiler-rt
    runtimes
    ;
}
