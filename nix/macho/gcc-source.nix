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
        # Leave the compiled Go test programs in the release archive.
        # Tar 1.12 matches the directory and its files separately.
        ${stage1.xzminidec}/bin/xzminidec < "$1" |
            tar xf - --exclude "gcc-${version}/libgo" --exclude "gcc-${version}/libgo/*" "$2"
        test -x "$2/configure"
        mv "$2" "$3"
    }
    unpack ${archive} gcc-${version} "$out"
    test ! -e "$out/libgo"
    test "$(cat "$out/gcc/BASE-VER")" = ${version}
    unpack ${src.gccModernGmpTarball} gmp-${src.gccModernGmpVersion} "$out/gmp"
    unpack ${src.gccModernMpfrTarball} mpfr-${src.gccModernMpfrVersion} "$out/mpfr"
    unpack ${src.gccModernMpcTarball} mpc-${src.gccModernMpcVersion} "$out/mpc"

    # As in scripts/unpack-gcc.sh, let configure create this header.
    rm "$out/mpc/src/mpc-impl.h"
  '';
}
