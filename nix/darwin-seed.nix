# Start the Intel Darwin stdenv without either downloaded bootstrap file.
# Stop before stage 1, whose compiler wrapper requires Clang and the SDK.
{
  nixpkgs,
  seedTag ? "",
}:
let
  system = "x86_64-darwin";
  seed = import ./stage0 { inherit system seedTag; };
  shell = "${seed.bash}/bin/bash";

  # Nixpkgs runs unpack/bin/bash unpack/bootstrap-tools-unpack.sh <payload>.
  # The compiler tree is already in the store. Link the other tools beside
  # it, selecting individual programs from stages that retain their parents.
  bootstrapFiles = {
    bootstrapTools = seed.cc;
    unpack = derivation {
      name = "darwin-seed-unpack";
      inherit system;
      builder = shell;
      PATH = "${seed.coreutils}/bin";
      args = [
        "-ec"
        ''
          mkdir -p "$out/bin"
          ln -s ${shell} "$out/bin/bash"
          printf '%s\n' "$script" > "$out/bootstrap-tools-unpack.sh"
        ''
      ];
      script = ''
        set -eu
        : "''${out:?}"
        export PATH=${seed.coreutils}/bin:${seed.text-tools}/bin
        driver=$1/tcc-darwin-cc-root
        mkdir -p "$out/bin"
        ln -s ${seed.bash}/bin/{bash,sh} ${seed.coreutils}/bin/* \
            ${seed.file-tools}/bin/* ${seed.make}/bin/make \
            ${seed.text-tools}/bin/{awk,gawk,sed,grep,egrep,fgrep,yacc} "$out/bin/"

        # Keep TinyCC's header and runtime lookup relative to the driver.
        ln -s "$driver"/{include,libexec,share} "$out/"
        ln -s "$driver/libexec/boot-ar" "$out/bin/ar"
        sed '1s|^#!.*|#!${shell}|' "$driver/bin/tcc-darwin-cc" > "$out/bin/cc"
        sed '1s|^#!.*|#!${shell}|' ${../scripts/boot-ranlib} > "$out/bin/ranlib"

        # The stdenv phase timer and TinyCC need two operations missing
        # from the first Coreutils. Fail on any other invocation.
        cat > "$out/bin/date" << 'EOF'
        #!${shell}
        [[ $# == 1 && $1 == +%s ]] || exit 2
        printf '%s\n' "$EPOCHSECONDS"
        EOF
        cat > "$out/bin/mktemp" << 'EOF'
        #!${shell}
        set -eu
        [[ $# == 1 && $1 == -d ]] || exit 2
        umask 077
        dir=$TMPDIR/tmp.$BASHPID.$RANDOM
        mkdir "$dir"
        printf '%s\n' "$dir"
        EOF
        chmod +x "$out/bin"/{cc,ranlib,date,mktemp}
      '';
    };
  };

  pkgs = import nixpkgs {
    inherit system;
    config.replaceBootstrapFiles = _: bootstrapFiles;
    overlays = [ ];
    # Keep Nixpkgs' raw inputs and its actual first stdenv.
    stdenvStages = args: args.lib.take 2 (import (nixpkgs + "/pkgs/stdenv") args);
  };

  # Fetch only the pinned release. Nixpkgs' stage 0 fetchurl expects
  # the downloaded bootstrap tools to include curl.
  src = derivation {
    inherit (pkgs.bzip2.src)
      name
      url
      outputHash
      outputHashMode
      ;
    system = "builtin";
    builder = "builtin:fetchurl";
    outputHashAlgo = "sha256";
  };
in
assert pkgs.stdenv.name == "bootstrap-stage0-stdenv-darwin";
{
  inherit bootstrapFiles seed;
  inherit (pkgs) stdenv;
  bzip2 = pkgs.stdenv.mkDerivation {
    pname = "bzip2";
    inherit (pkgs.bzip2) version;
    inherit src;
    # GNU tar 1.12 needs a separate decompressor. The normal post-unpack
    # and fixup hooks require GNU find, which we do not have yet.
    sourceRoot = "bzip2-${pkgs.bzip2.version}";
    unpackPhase = ''
      gzip -dc "$src" > source.tar
      tar xf source.tar
    '';
    postPatch = ''
      # bzip2 includes this header but never calls times().
      sed -i '/<sys\/times.h>/d' bzip2.c
      # The driver reads archive members directly. Skip the Makefile's
      # probe for a host ranlib and its native symbol index.
      sed -i '/@if ( test -f $(RANLIB)/,/^[[:space:]]*fi$/d' Makefile
    '';
    dontConfigure = true;
    makeFlags = [
      "CC=cc"
      "AR=ar"
      "CFLAGS=-D_FILE_OFFSET_BITS=64"
    ];
    buildFlags = [ "bzip2" ];
    doCheck = true;
    checkTarget = "test";
    installPhase = ''
      mkdir -p "$out/bin"
      cp bzip2 "$out/bin/"
    '';
    dontFixup = true;
    allowedReferences = [ ];
  };
}
