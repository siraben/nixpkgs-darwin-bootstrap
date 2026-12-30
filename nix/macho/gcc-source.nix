# The seed tar predates --strip-components. Keep the release names during
# extraction, then move GCC's arithmetic prerequisites into the source tree.
{
  stage1,
  version,
  archive,
}:
let
  src = import ../sources.nix;
in
stage1.stdenv.mkDerivation {
  name = "darwin-seed-gcc-${version}-source";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    unpack() {
        ${stage1.xzminidec}/bin/xzminidec < "$1" | tar xf - "$2"
        test -x "$2/configure"
        mv "$2" "$3"
    }
    unpack ${archive} gcc-${version} "$out"
    test "$(cat "$out/gcc/BASE-VER")" = ${version}
    unpack ${src.gccModernGmpTarball} gmp-${src.gccModernGmpVersion} "$out/gmp"
    unpack ${src.gccModernMpfrTarball} mpfr-${src.gccModernMpfrVersion} "$out/mpfr"
    unpack ${src.gccModernMpcTarball} mpc-${src.gccModernMpcVersion} "$out/mpc"

    # As in scripts/unpack-gcc.sh, let configure create this header.
    rm "$out/mpc/src/mpc-impl.h"
  '';
}
