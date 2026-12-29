# Select released sources by name. The shell and Nix builds share the
# same pins through GCC 10. Nix uses additional sources for later stages.
let
  archives = import ./archives.nix;
in
rec {
  gcc46Version = "4.6.4";
  gcc46Tarball = archives."gcc-${gcc46Version}.tar.bz2";
  gcc46GmpTarball = archives."gmp-4.3.2.tar.bz2";
  gcc46MpfrTarball = archives."mpfr-2.4.2.tar.bz2";
  gcc46MpcTarball = archives."mpc-0.8.1.tar.gz";

  gcc10Version = "10.5.0";
  gcc10Tarball = archives."gcc-${gcc10Version}.tar.xz";

  gccLatestVersion = "16.2.0";
  gccLatestTarball = archives."gcc-${gccLatestVersion}.tar.xz";

  gnuHelloVersion = "2.12.3";
  gnuHelloTarball = archives."hello-${gnuHelloVersion}.tar.gz";

  gccModernGmpVersion = "6.3.0";
  gccModernGmpTarball = archives."gmp-${gccModernGmpVersion}.tar.xz";

  gccModernMpfrVersion = "4.2.2";
  gccModernMpfrTarball = archives."mpfr-${gccModernMpfrVersion}.tar.xz";

  gccModernMpcVersion = "1.4.1";
  gccModernMpcTarball = archives."mpc-${gccModernMpcVersion}.tar.xz";

  gccModernIslVersion = "0.28.1";
  gccModernIslTarball = archives."isl-${gccModernIslVersion}.tar.xz";

  gnupatchVersion = "2.8.1";
  gnupatchTarball = archives."patch-${gnupatchVersion}.tar.xz";

  coreutilsVersion = "5.0";
  coreutilsTarball = archives."coreutils-${coreutilsVersion}.tar.gz";
  coreutilsMakefile = archives."main.mk";
  coreutilsPatches = [
    archives."modechange.patch"
    archives."mbstate.patch"
    archives."ls-strcmp.patch"
    archives."touch-dereference.patch"
    archives."expr-strcmp.patch"
    archives."sort-locale.patch"
    archives."uniq-fopen.patch"
  ];
}
