{
  bootstrap-gnumake,
  boot-patch,
  cctools,
  darwin,
  gcc46DarwinBootstrapSrc,
  gcc46Version,
  tinycc-darwin-cc,
  runCommand,
  stdenv,
  ...
}:
runCommand "gcc-${gcc46Version}-all-gcc"
  {
    __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
  }
  ''
    share="$out/share/darwin-bootstrap"
    mkdir -p "$out/bin" "$share/work/src"

    # Keep the precise tools recorded by configure alive for the libgcc
    # build. Sign private copies for repeated execution under Rosetta.
    export CODESIGN_ALLOCATE=${cctools}/bin/codesign_allocate
    export PATH=${bootstrap-gnumake}/bin:$PATH
    export DARWIN_SIGNED_BUILD_TOOLS="$share/signed-build-tools"
    source ${../scripts/darwin/prepare-signed-build-tools.sh}
    prepare_signed_cctools ${cctools} ${darwin.sigtool}
    export PATH="$DARWIN_SIGNED_CCTOOLS:$DARWIN_SIGNED_BUILD_TOOLS:$PATH"
    export CONFIG_SHELL="$DARWIN_SIGNED_BUILD_TOOLS/bash"
    export SHELL="$CONFIG_SHELL"

    # The driver resolves all its tools relative to its own installation.
    # Only its signing helper needs the private signer paths.
    driver="$DARWIN_SIGNED_BUILD_TOOLS/tinycc"
    /bin/cp -R ${tinycc-darwin-cc} "$driver"
    /bin/cp ${darwin.signingUtils} "$DARWIN_SIGNED_BUILD_TOOLS/tinycc-signing-utils"
    /bin/chmod u+w "$DARWIN_SIGNED_BUILD_TOOLS/tinycc-signing-utils" \
      "$driver/libexec" "$driver/libexec/sign"
    substituteInPlace "$DARWIN_SIGNED_BUILD_TOOLS/tinycc-signing-utils" \
      --replace-fail ${cctools}/bin/codesign_allocate "$DARWIN_SIGNED_CCTOOLS/codesign_allocate" \
      --replace-fail ${darwin.sigtool}/bin/codesign "$DARWIN_SIGNED_SIGNING_TOOLS/codesign" \
      --replace-fail ${darwin.sigtool}/bin/sigtool "$DARWIN_SIGNED_SIGNING_TOOLS/sigtool"
    substituteInPlace "$driver/libexec/sign" \
      --replace-fail ${stdenv.shell} "$CONFIG_SHELL" \
      --replace-fail ${darwin.signingUtils} "$DARWIN_SIGNED_BUILD_TOOLS/tinycc-signing-utils" \
      --replace-fail ${darwin.sigtool}/bin/sigtool "$DARWIN_SIGNED_SIGNING_TOOLS/sigtool"

    export MAKE="$DARWIN_SIGNED_BUILD_TOOLS/make"
    export CC="$CONFIG_SHELL $driver/bin/tcc-darwin-cc"
    export AR="$driver/libexec/boot-ar" RANLIB=${../../scripts/boot-ranlib}
    export BOOT_AR="$AR"
    export NM="$DARWIN_SIGNED_CCTOOLS/nm"
    export STRIP="$DARWIN_SIGNED_CCTOOLS/strip"
    export LIPO="$DARWIN_SIGNED_CCTOOLS/lipo"
    export OTOOL="$DARWIN_SIGNED_CCTOOLS/otool"
    export TCC_DARWIN_CACHE_DIR="$PWD/tcc-cache"

    cd "$share/work"
    cp -R ${gcc46DarwinBootstrapSrc}/. src/
    chmod -R u+w src
    headers="$driver/include/tcc-darwin-bootstrap"
    GNUPATCH=${boot-patch}/bin/boot-patch \
      PREPARE_SOURCE_PATCH=${../patches/gcc-4.6/prepare-source.patch} \
      "$CONFIG_SHELL" ${../scripts/gcc-4.6/prepare-source.sh} "$headers"
    jobs="''${NIX_BUILD_CORES:-1}"
    case "$jobs" in 0) jobs=1 ;; esac
    "$CONFIG_SHELL" ${../../scripts/build-gcc46.sh} "$out" "$headers" ${./fixtures} c "$jobs"
  ''
