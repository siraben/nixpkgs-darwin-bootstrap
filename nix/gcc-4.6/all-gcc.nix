{
  bootstrap-gnumake,
  boot-patch,
  darwinBuildTools,
  gcc46DarwinBootstrapSrc,
  gcc46Version,
  tinycc-darwin-cc,
  runCommand,
  ...
}:
runCommand "gcc-${gcc46Version}-all-gcc"
  {
    __impureHostDeps = import ../scripts/darwin/orchestration-host-deps.nix;
  }
  ''
    share="$out/share/darwin-bootstrap"
    mkdir -p "$out/bin" "$share/work/src"

    # Configure records absolute paths for later stages. Keep a stable
    # directory with the signed utilities and the chain's own Make.
    ${darwinBuildTools.setup}
    export DARWIN_SIGNED_BUILD_TOOLS="$share/signed-build-tools"
    mkdir "$DARWIN_SIGNED_BUILD_TOOLS"
    ln -s ${darwinBuildTools.tools}/bin/* ${darwinBuildTools.tools}/cctools \
      ${bootstrap-gnumake}/bin/make "$DARWIN_SIGNED_BUILD_TOOLS/"
    driver="$DARWIN_SIGNED_BUILD_TOOLS/tinycc"
    ln -s ${tinycc-darwin-cc} "$driver"
    export DARWIN_SIGNED_CCTOOLS="$DARWIN_SIGNED_BUILD_TOOLS/cctools"
    export PATH="$DARWIN_SIGNED_BUILD_TOOLS:$DARWIN_SIGNED_CCTOOLS:$PATH"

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
