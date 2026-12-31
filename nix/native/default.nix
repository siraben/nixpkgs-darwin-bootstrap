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
  # Python and CMake unpack their own archives. LLVM comes from the
  # already patched tree shared with compiler-rt and the C++ runtimes.
  patchSource = ''
    patch_source() {
        for file in $patches; do
            ${stage1.seed.tools}/bin/boot-patch -d "$1" -p1 "$file"
        done
    }
  '';
  build =
    {
      pname,
      version,
      src,
      script,
      patches ? [ ],
      extra ? [ ],
    }:
    stage1.stdenv.mkDerivation {
      pname = "darwin-seed-${pname}";
      inherit version src patches;
      buildCommand = ''
        set -eu -o pipefail
        export SHELL="$BASH" CONFIG_SHELL="$BASH" SOURCE_DATE_EPOCH=1
        export SDKROOT=${sdk.sdkroot} MACOSX_DEPLOYMENT_TARGET=10.15
        export AS=${assembler}/bin/as LD=${linker}/bin/ld NM=${nm}/bin/nm
        export CC=${gcc10}/bin/gcc CXX=${gcc10}/bin/g++
        export CFLAGS="-O1 -g0" CXXFLAGS="-O0 -g0"
        export PATH="${binPath (extra ++ tools)}:$PATH"
        export MAKE="$(type -P make)"
        ${if patches == [ ] then "" else patchSource}
        source ${script}
      '';
    };
  python = build rec {
    pname = "python";
    version = "3.11.18";
    src = archives."Python-${version}.tar.xz";
    patches = [ ./python-darwin.patch ];
    script = ./python.sh;
    extra = [ xz ];
  };

  cmake = build rec {
    pname = "cmake";
    version = "4.1.6";
    src = archives."cmake-${version}.tar.gz";
    patches = [ ./cmake-bootstrap.patch ];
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
in
{
  inherit cmake python llvm;
}
// import ./runtimes.nix {
  inherit (stage1) stdenv;
  inherit
    sdk
    llvmSource
    llvm
    cmake
    python
    uname
    ;
}
