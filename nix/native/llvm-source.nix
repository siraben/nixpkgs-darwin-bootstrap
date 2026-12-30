# Clang, LLD and the runtimes must agree on a release. The stdenv
# already pins the full Git archive for LLVM's later rebuild.
{ stage1 }:
let
  inherit (stage1) seed;
  inherit (import ../darwin-stdenv/sources.nix) pins;
  version = "21.1.8";
  url = "https://github.com/llvm/llvm-project/archive/llvmorg-${version}.tar.gz";
in
assert pins.${url}.format == "tar";
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-llvm-source";
  inherit version;
  src = pins.${url}.file;
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    top=llvm-project-llvmorg-$version
    gzip -dc "$src" | tar xf - --exclude='*/test/*' --exclude='*/unittests/*' \
        "$top"/{cmake,llvm,clang,lld,compiler-rt,libcxx,libcxxabi,libunwind,libc,runtimes,third-party}
    mv "$top" "$out"
    cd "$out"
    ${seed.tools}/bin/boot-patch -s ${./sign-intel.patch}
    ${seed.tools}/bin/boot-patch -s ${./atomic-output.patch}
    ${seed.tools}/bin/boot-patch -s ${./single-module.patch}
    ${seed.tools}/bin/boot-patch -s ${./arm64-atomics.patch}
    ${seed.tools}/bin/boot-patch -s ${./reexport-dylib.patch}
    ${seed.tools}/bin/boot-patch -s ${./stack-size.patch}
    ${seed.tools}/bin/boot-patch -s ${./lipo-archives.patch}
    ${seed.tools}/bin/boot-patch -s ${./macho-only.patch}
    for project in llvm clang lld compiler-rt libcxx libcxxabi libunwind runtimes; do
        test -s "$project/CMakeLists.txt"
    done
  '';
}
