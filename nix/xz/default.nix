# Bootstrap full XZ Utils with the small decoder that already reads GCC.
{ stage1 }:
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-xz";
  version = "5.8.4";
  src = (import ../archives.nix)."xz-5.8.4.tar.xz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    ${stage1.xzminidec}/bin/xzminidec < "$src" | tar xf -
    cd "xz-$version"
    cat ${./config.h} > config.h
    cp ${./poll.h} poll.h
    cp ${./poll.c} poll.c
    cp ${../libgen/libgen.h} libgen.h
    cp ${../libgen/dirname.c} dirname.c
    source ${./build.sh}
  '';
}
