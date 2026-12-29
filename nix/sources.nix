{ fetchurl, gcc_latest }:

let
  releases = import ./archives.nix;
  archive = name: fetchurl releases.${name};
in
rec {
  mesVersion = "0.28";
  mesTarball = archive "mes-${mesVersion}.tar.gz";

  gcc46Version = "4.6.4";
  gcc46Tarball = archive "gcc-${gcc46Version}.tar.bz2";

  gcc46GmpTarball = archive "gmp-4.3.2.tar.bz2";

  gcc46MpfrTarball = archive "mpfr-2.4.2.tar.bz2";

  gcc46MpcTarball = archive "mpc-0.8.1.tar.gz";

  gcc10Version = "10.5.0";
  gcc10Tarball = archive "gcc-${gcc10Version}.tar.xz";

  gccLatestVersion = gcc_latest.version;

  gccLatestTarball = fetchurl {
    url = "mirror://gnu/gcc/gcc-${gccLatestVersion}/gcc-${gccLatestVersion}.tar.xz";
    hash = "sha256-5nOOKVl/czJwcxqpBgDzf/3ARQed/CfsfoGSzIEIXD4=";
  };

  gnuHelloVersion = "2.12.3";

  gnuHelloTarball = fetchurl {
    url = "mirror://gnu/hello/hello-${gnuHelloVersion}.tar.gz";
    hash = "sha256-DV9gFUOC/uELEUocNOeF2LH0kgc64tOm97FHaHs2aqA=";
  };

  gccModernGmpVersion = "6.3.0";
  gccModernGmpTarball = archive "gmp-${gccModernGmpVersion}.tar.xz";

  gccModernMpfrVersion = "4.2.2";
  gccModernMpfrTarball = archive "mpfr-${gccModernMpfrVersion}.tar.xz";

  gccModernMpcVersion = "1.4.1";
  gccModernMpcTarball = archive "mpc-${gccModernMpcVersion}.tar.xz";

  gccModernIslVersion = "0.28.1";
  gccModernIslTarball = archive "isl-${gccModernIslVersion}.tar.xz";

  gnumakeVersion = "4.4.1";
  gnumakeTarball = archive "make-${gnumakeVersion}.tar.gz";

  gnupatchVersion = "2.8.1";

  gnupatchTarball = fetchurl {
    url = "mirror://gnu/patch/patch-${gnupatchVersion}.tar.xz";
    hash = "sha256-MkDHlZxTR8jtNH48QgHAM3v0JA1c8J1oiJ5Y7qujDhc=";
  };

  coreutilsVersion = "5.0";
  coreutilsLiveBootstrap = "https://raw.githubusercontent.com/fosslinux/live-bootstrap/390b0f2633f1fbcf0da8120fae580df6ab81e178/steps/coreutils-${coreutilsVersion}";

  coreutilsTarball = fetchurl {
    url = "mirror://gnu/coreutils/coreutils-${coreutilsVersion}.tar.gz";
    hash = "sha256-wnznXj9iRV9PrPTz/VW8njh30KsdXAQmyU2haMw0mIM=";
  };

  coreutilsMakefile = fetchurl {
    url = "${coreutilsLiveBootstrap}/mk/main.mk";
    hash = "sha256-zdGb+WebOqRY5X1bQXqrzlJo4NEULVoz1Rm7zlgnT1o=";
  };

  coreutilsPatches = [
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/modechange.patch";
      hash = "sha256-gsQw3dzoYtBpfFw0SWM4CrZh9gqG/vzVKc7joZ1jqIU=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/mbstate.patch";
      hash = "sha256-Zt82tfrBA3aJeFklgIlutqbaqLHObnYV0O5kh99MTAQ=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/ls-strcmp.patch";
      hash = "sha256-z00Tisou0/ei56/aYCpCUnxp8z4AVfg99lz5xuWC2qM=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/touch-getdate.patch";
      hash = "sha256-6pDB8cnmdHw3dkqFRqc9/lSR0DgptFg1qezt1f8r5Cw=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/touch-dereference.patch";
      hash = "sha256-aVaUjT9bH5lYtUKyAq01Y7ir5PYAuHWO8A30+Sx3wcs=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/expr-strcmp.patch";
      hash = "sha256-uRQq7+4ZzMDAiJMxoiJtOnTBYTykj/iOxPfwphgRKD8=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/sort-locale.patch";
      hash = "sha256-Y3laKPe2n9eU9nw8Fr6wYM76zaf2Jqaodi3YRlpLRzY=";
    })
    (fetchurl {
      url = "${coreutilsLiveBootstrap}/patches/uniq-fopen.patch";
      hash = "sha256-H7KY6se4qB4flIg/ZxqwGiPBV3NNwIcdsHfNPsuxuqk=";
    })
  ];

  nyaccVersion = "4.0.0";
  nyaccTarball = archive "nyacc-${nyaccVersion}.tar.gz";
}
