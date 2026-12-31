# Use the pinned wrappers even before Clang is available. Every tool
# on this path came from the seed-backed first stdenv.
{
  nixpkgs,
  stage1,
  packages,
}:
let
  lib = import (nixpkgs + "/lib");
  support = nixpkgs + "/pkgs/build-support";
  bootstrap = builtins.head stage1.stdenv.initialPath;
  inherit (packages)
    seed-gcc46
    seed-apple-sdk
    seed-as
    seed-ld
    seed-nm
    seed-coreutils-extra
    seed-uname
    seed-findutils
    seed-jq
    seed-patch
    seed-tar
    seed-bzip2
    seed-xz
    ;
  tools = stage1.stdenv.mkDerivation {
    name = "darwin-seed-native-tools";
    buildCommand = ''
      mkdir -p "$out/bin"
      keep=()
      for tool in ${bootstrap}/bin/*; do
          case ''${tool##*/} in
              cc | ar | ranlib | cp | cut | date | head | ln | mktemp | readlink | tail | tar | touch) continue ;;
          esac
          keep+=("$tool")
      done
      ln -s "''${keep[@]}" ${seed-coreutils-extra}/bin/* ${seed-uname}/bin/* \
          ${seed-findutils}/bin/* ${seed-jq}/bin/* ${seed-patch}/bin/* \
          ${seed-tar}/bin/* ${seed-bzip2}/bin/* ${seed-xz}/bin/* "$out/bin/"
    '';
  };
  binaries = stage1.stdenv.mkDerivation {
    pname = "darwin-seed-bintools";
    version = lib.getVersion seed-as;
    buildCommand = ''
      mkdir -p "$out/bin"
      ln -s ${seed-as}/bin/as ${seed-ld}/bin/ld ${seed-nm}/bin/nm \
          ${bootstrap}/bin/{ar,ranlib} "$out/bin/"
    '';
  };
  # GCC 4.6 accepts only single-digit 10.x deployment targets. Keep the
  # Intel SDK version while this compiler targets the earliest LC_MAIN.
  platform = stage1.stdenv.hostPlatform // {
    darwinMinVersion = "10.8";
  };
  stdenvNoCC = stage1.stdenv.override {
    buildPlatform = platform;
    hostPlatform = platform;
    targetPlatform = platform;
    name = "darwin-seed-wrapper-stdenv";
    initialPath = [ tools ];
    cc = null;
  };

  common = {
    inherit lib stdenvNoCC;
    coreutils = tools;
    gnugrep = tools;
    runtimeShell = tools // {
      shellPath = "/bin/bash";
    };
    apple-sdk = seed-apple-sdk;
    inherit (stage1) expand-response-params;
    nativeTools = false;
    # The GCC driver already selects the SDK and links libSystem.
    nativeLibc = true;
  };
  bintools = import (support + "/bintools-wrapper") (
    common
    // {
      bintools = binaries;
      isCCTools = true;
      defaultHardeningFlags = [
        "format"
        "pic"
        "strictoverflow"
      ];
    }
  );
  cc = import (support + "/cc-wrapper") (
    common
    // {
      inherit bintools;
      cc = seed-gcc46;
      isGNU = true;
      useCcForLibs = false;
      # Programs linked to libSystem need the SDK's structures. TinyCC's
      # placeholder passwd, for example, has no pw_change or pw_class.
      # GCC 4.6 predates __has_include. Resolve the SDK's size_t probe
      # once here and keep the remaining feature tests intact.
      extraBuildCommands = ''
        headers=${seed-apple-sdk.sdkroot}/usr/include
        test -f "$headers/sys/_types/_size_t.h"
        mkdir -p "$out/include/malloc"
        cat "$headers/malloc/_malloc.h" > "$out/include/malloc/_malloc.h"
        ${stage1.seed.tools}/bin/boot-patch -d "$out/include" -p1 ${./malloc-size-t.patch}
        echo "-isystem $out/include -isystem $headers" >> "$out/nix-support/libc-cflags"
      '';
    }
  );
  stdenv = stdenvNoCC.override (old: {
    inherit cc;
    name = "darwin-seed-native-stdenv";
    preHook = old.preHook + ''
      export BOOT_AR=${binaries}/bin/ar
    '';
  });
  check = stdenv.mkDerivation {
    name = "darwin-seed-wrapper-check";
    buildCommand = ''
      cat > "seed source.c" << 'EOF_C'
      #include <pwd.h>
      #include <stdlib.h>
      #include <unistd.h>
      int main(void) {
          struct passwd entry = { 0 };
          return entry.pw_change == 0 && entry.pw_class == NULL ? ANSWER : 1;
      }
      EOF_C
      printf '%s\n' '-c "seed source.c" -DANSWER=42 -o "seed file.o"' > flags
      "$CC" @flags
      "$LD" -syslibroot "${seed-apple-sdk.sdkroot}" "seed file.o" -lSystem -o linked
      status=0
      ./linked || status=$?
      test "$status" = 42
      mkdir "$out"
      cp linked "$out/"
    '';
  };
in
{
  inherit
    tools
    binaries
    stdenvNoCC
    bintools
    cc
    stdenv
    check
    ;
}
