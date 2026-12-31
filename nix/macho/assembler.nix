# Build the x86_64 assembler directly. Apple's multi-architecture driver
# dispatches to Clang by default, which would introduce a bootstrap cycle.
{ stage1 }:
let
  inherit (stage1) seed;
  inherit (import ../darwin-stdenv/sources.nix) pins;
  version = "1010.6";
  url = "https://github.com/apple-oss-distributions/cctools/archive/cctools-${version}.tar.gz";
in
assert pins.${url}.format == "tar";
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-as";
  inherit version;
  src = pins.${url}.file;
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    root=cctools-cctools-${version}
    gzip -dc "$src" | tar -xf - "$root/as" "$root/include" "$root/libstuff"
    cd "$root"
    ${seed.tools}/bin/boot-patch -p1 < ${./as/seed.patch}
    ${seed.tools}/bin/boot-patch -p1 < ${./as/deployment.patch}
    ${seed.tools}/bin/boot-patch -p1 < ${./as/opcodes.patch}
    ${seed.tools}/bin/boot-patch -p1 < ${./as/headers.patch}
    compat=$PWD/compat
    mkdir -p "$compat"/{mach,stuff}
    cp ${./as/include/libc.h} "$compat/libc.h"
    cp ${./as/include/mach/machine.h} "$compat/mach/machine.h"
    cp ${./as/include/stuff/bytesex.h} "$compat/stuff/bytesex.h"
    source ${./as/build.sh}
  '';
}
