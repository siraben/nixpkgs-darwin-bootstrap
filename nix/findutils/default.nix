# The release tarball contains the gnulib revision used by live-bootstrap.
{ stage1 }:
let
  inherit (stage1) seed;
in
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-findutils";
  version = "4.2.33";
  src = (import ../archives.nix)."findutils-4.2.33.tar.gz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    gzip -dc "$src" | tar xf -
    cd "findutils-$version"
    ${seed.tools}/bin/boot-patch -p1 < ${./bootstrap.patch}
    # Nixpkgs checks for executable configure scripts before patching libtool.
    ${seed.tools}/bin/boot-patch -p1 < ${./executable.patch}
    cp ${./config.h} config.h
    cp ${./seed.c} seed.c
    source ${./build.sh}
  '';
}
