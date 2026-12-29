# GCC looks for its arithmetic libraries in these four subdirectories.
# Unpack each release directly at its final path and retain hidden files.
{
  gccModernGmpTarball,
  gccModernMpfrTarball,
  gccModernMpcTarball,
  gccModernIslTarball,
  runCommand,
  ...
}:
{ version, tarball }:
runCommand "gcc-${version}-source" { } ''
  unpack() {
    mkdir -p "$1"
    tar -xf "$2" --strip-components=1 -C "$1"
    test -x "$1/configure"
  }
  unpack "$out" ${tarball}
  unpack "$out/gmp" ${gccModernGmpTarball}
  unpack "$out/mpfr" ${gccModernMpfrTarball}
  unpack "$out/mpc" ${gccModernMpcTarball}
  unpack "$out/isl" ${gccModernIslTarball}
  test "$(cat "$out/gcc/BASE-VER")" = "${version}"
''
