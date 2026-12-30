{
  stdenv,
  target ? stdenv.hostPlatform,
  sdk,
  llvmSource,
  llvm,
  cmake,
  python,
  uname,
}:
let
  binPath = packages: builtins.concatStringsSep ":" (map (tool: "${tool}/bin") packages);
  # From here on, compile assembly with Clang and link Mach-O with LLD.
  # The SDK describes libSystem. It supplies no programs on PATH.
  clangTools = [
    llvm
    cmake
  ];
  buildWithClang =
    {
      pname,
      script,
      extra ? [ ],
      env ? { },
    }:
    stdenv.mkDerivation (
      env
      // {
        pname = "darwin-seed-${pname}";
        inherit (llvmSource) version;
        src = llvmSource;
        arch = target.darwinArch;
        buildCommand = ''
          set -eu -o pipefail
          export SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
          export SDKROOT=${sdk.sdkroot}
          export MACOSX_DEPLOYMENT_TARGET=${target.darwinMinVersion}
          export PATH="${binPath (clangTools ++ extra)}:$PATH"
          export CC=${llvm}/bin/clang CXX=${llvm}/bin/clang++
          export AR=${llvm}/bin/llvm-ar RANLIB=${llvm}/bin/llvm-ranlib
          export LD=${llvm}/bin/ld64.lld NM=${llvm}/bin/llvm-nm
          source ${script}
        '';
      }
    );
  compiler-rt = buildWithClang {
    pname = "compiler-rt";
    script = ./compiler-rt.sh;
    env = {
      rtProject = ./compiler-rt.cmake;
      rtProbe = ./check-builtins.c;
      allowedReferences = [ ];
    };
  };
  runtimes = buildWithClang {
    pname = "runtimes";
    script = ./runtimes.sh;
    extra = [
      python
      uname
    ];
    env = {
      compilerRT = compiler-rt;
      allowedReferences = [ "out" ];
    };
  };
in
{
  inherit buildWithClang compiler-rt runtimes;
}
