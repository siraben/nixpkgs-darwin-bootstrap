# A C-only first pass through the Intel Darwin stage 1 recipe. A real
# Darwin Clang, SDK and native linker are still needed before stage xclang.
{
  nixpkgs,
  seedTag ? "",
}:
let
  system = "x86_64-darwin";
  # Keep the C tools, the unpack script and each later use of boot-patch
  # on the same path back to hex0.
  inherit (import ./darwin-seed.nix { inherit nixpkgs seedTag; }) bootstrapFiles bzip2 seed;

  # Expose the first stage's driver and archive tools to Nixpkgs. The
  # driver resolves its own symlink to find the bootstrap headers.
  compiler =
    prev:
    prev.stdenv.mkDerivation {
      name = "darwin-seed-cc";
      buildCommand = ''
        mkdir -p "$out/bin" "$out/nix-support"
        for tool in cc ar ranlib; do
            ln -s "$(type -P "$tool")" "$out/bin/$tool"
        done
        cat > "$out/nix-support/setup-hook" << EOF
        export CC=$out/bin/cc AR=$out/bin/ar RANLIB=$out/bin/ranlib
        export BOOT_AR=$out/bin/ar
        EOF
      '';
      passthru = {
        cc = seed.cc;
        targetPrefix = "";
        isTinyCC = true;
      };
    };

  stdenvStages =
    args:
    let
      stages = import (nixpkgs + "/pkgs/stdenv") args;
      stage1 =
        prev:
        let
          stage = (builtins.elemAt stages 2) prev;
        in
        assert stage.stdenv.name == "bootstrap-stage1-stdenv-darwin";
        stage
        // {
          stdenv = stage.stdenv.override (
            old:
            # The bootstrap libc supplies its own headers. Delay the SDK
            # only for these C tools. Notice new upstream inputs.
            assert map (p: p.pname) old.extraBuildInputs == [ "apple-sdk" ];
            {
              cc = compiler prev;
              extraBuildInputs = [ ];
            }
          );
        };
    in
    args.lib.take 2 stages ++ [ stage1 ];

  xzRev = "52f2742ffcc8e19ad8fed94c03b8b16337b28bd0";
  # Select the source directory explicitly. GNU tar 1.12 would otherwise
  # extract GitHub's global PAX header as an ordinary file.
  unpackPhase = ''
    gzip -dc "$src" > source.tar
    tar xf source.tar "''${sourceRoot%%/*}"
  '';

  pkgs = import nixpkgs {
    inherit system stdenvStages;
    config.replaceBootstrapFiles = _: bootstrapFiles;
    overlays = [ ];
  };
in
{
  inherit (pkgs) stdenv;
  inherit bzip2 seed seedTag;

  # Compile the pinned wrapper helper exactly as Nixpkgs does. Compare
  # its NUL-delimited output with the earlier M2 implementation.
  expand-response-params = pkgs.expand-response-params.overrideAttrs {
    dontConfigure = true;
    dontFixup = true;
    allowedReferences = [ ];
    doCheck = true;
    checkPhase = ''
      printf '%s\n' '"one two" -DVALUE=42' > flags
      printf '%s\n' '@flags "" @missing' > arguments
      ${seed.expand-response-params}/bin/expand-response-params @arguments > early
      ./expand-response-params @arguments > current
      cmp early current
    '';
  };

  # The Apple installer stores the XAR table of contents in zlib format.
  # Use the release's static Makefile and keep both Nixpkgs patches.
  zlib = pkgs.stdenv.mkDerivation {
    inherit (pkgs.zlib) pname version patches;
    src = derivation {
      inherit (pkgs.zlib.src) name outputHash outputHashMode;
      url = builtins.head pkgs.zlib.src.urls;
      system = "builtin";
      builder = "builtin:fetchurl";
      outputHashAlgo = "sha256";
    };
    sourceRoot = "zlib-${pkgs.zlib.version}";
    inherit unpackPhase;
    patchPhase = ''
      for patch in $patches; do
          ${seed.tools}/bin/boot-patch -p1 < "$patch"
      done
    '';
    dontConfigure = true;
    makefile = "Makefile.in";
    makeFlags = [ "CFLAGS=-DHAVE_UNISTD_H=1" ];
    buildFlags = [ "static" ];
    doCheck = true;
    checkTarget = "teststatic";
    installPhase = ''
      mkdir -p "$out/include" "$out/lib"
      cp zlib.h zconf.h "$out/include/"
      cp libz.a "$out/lib/"
    '';
    dontFixup = true;
    allowedReferences = [ ];
  };

  # GCC releases use CRC64, and XZ Utils uses SHA-256. Keep
  # the SDK reader's single-block library independent of this executable.
  xzminidec = pkgs.stdenv.mkDerivation {
    pname = "xzminidec";
    version = builtins.substring 0 7 xzRev;
    src = (import ./archives.nix)."${xzRev}.tar.gz";
    sourceRoot = "xz-embedded-${xzRev}/userspace";
    inherit unpackPhase;
    dontConfigure = true;
    makeFlags = [
      "CC=cc"
      "CFLAGS="
      "BCJ_CPPFLAGS="
    ];
    preBuild = ''
      makeFlagsArray+=("CPPFLAGS=-DXZ_USE_CRC64 -DXZ_USE_SHA256 -DXZ_DEC_CONCATENATED -DXZ_DEC_DYNALLOC")
    '';
    buildFlags = [ "xzminidec" ];
    installPhase = ''
      mkdir -p "$out/bin"
      cp xzminidec "$out/bin/"
    '';
    dontFixup = true;
    allowedReferences = [ ];
  };

  # PBZX carries independent LZMA2 streams. Each block supplies its own
  # output size, so use the single-call decoder and its CRC32 frame checks.
  xz-embedded = pkgs.stdenv.mkDerivation {
    pname = "xz-embedded";
    version = builtins.substring 0 7 xzRev;
    src = (import ./archives.nix)."${xzRev}.tar.gz";
    sourceRoot = "xz-embedded-${xzRev}/userspace";
    inherit unpackPhase;
    dontConfigure = true;
    makeFlags = [
      "CC=cc"
      "CFLAGS="
      "BCJ_CPPFLAGS="
      "CPPFLAGS=-DXZ_DEC_SINGLE"
    ];
    buildFlags = [
      "xz_crc32.o"
      "xz_dec_stream.o"
      "xz_dec_lzma2.o"
    ];
    postBuild = ''
      "$AR" rc libxz.a xz_*.o
      "$RANLIB" libxz.a
    '';
    doCheck = true;
    checkPhase = ''
      "$CC" -I../linux/include/linux buftest.c libxz.a -o buftest
      ${seed.raw} ${./stage0/xz-test.hex0} sample.xz
      ./buftest < sample.xz > result 2> status
      # buftest prints the decoder status. XZ_STREAM_END is 1.
      test "$(cat status)" = 1
      printf 'Darwin\n%.0s' {1..8} > expected
      cmp expected result
    '';
    installPhase = ''
      mkdir -p "$out/include" "$out/lib"
      cp ../linux/include/linux/xz.h "$out/include/"
      cp libxz.a "$out/lib/"
    '';
    dontFixup = true;
    allowedReferences = [ ];
  };
}
