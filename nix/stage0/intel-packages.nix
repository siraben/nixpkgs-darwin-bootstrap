# Expose the tools under the conventional package names. In particular,
# both GCC routes use the very same cc1 and cc1plus files. This part of
# the graph is independent of stdenv, the SDK and Nixpkgs' binary tools.
{
  seedTag ? "",
}:
let
  system = "x86_64-darwin";
  stage = import ./. { inherit system seedTag; };
  host = import ./host-tools.nix;
  # The porting helper and M1 edition of the patcher are useful for
  # inspecting the hand-written sources. They depend on the early tools
  # but are not prerequisites for Mes.
  helper =
    name: program: recipe:
    derivation {
      inherit name system;
      builder = "/bin/sh";
      __impureHostDeps = host.files;
      args = [
        "-ec"
        ''
          export ROOT=${stage.tools.inputs} TARGET="$PWD"
          export PATH=${stage.tools}/bin:/usr/bin:/bin SOURCES="$ROOT/sources"
          mkdir bin "$out" "$out/bin"
          ${recipe}
          macho-sign "bin/${program}" "$out/bin/${program}"
        ''
      ];
    };
  subtree =
    name: directory:
    derivation {
      inherit name system directory;
      builder = "/bin/sh";
      args = [
        "-ec"
        ''
          test -d "$directory"
          exec /bin/ln -s "$directory" "$out"
        ''
      ];
      __impureHostDeps = [ "/bin/ln" ];
    };
in
{
  # Use one public name for each build in the shared graph. Smaller
  # packages below point into these outputs without rebuilding anything.
  hex0-raw = stage.raw;
  bootstrap-tools = stage.tools;
  inherit (stage)
    mes
    tinycc-m1
    tinycc
    gcc46-frontends
    ;
  mes-libc = stage.libc;
  mes-libc-tcc = stage.libc-tcc;
  tinycc-tools = stage.cc;
  gcc46-standalone = stage.gcc46;

  # Preserve the package layout for callers that expect bin/hex0.
  # The raw file above is the builder for the independent stages.
  hex0 = derivation {
    name = "hex0";
    inherit system;
    builder = "/bin/sh";
    __impureHostDeps = [
      "/bin/mkdir"
      "/bin/ln"
    ];
    args = [
      "-ec"
      ''
        share="$out/share/darwin-bootstrap"
        /bin/mkdir -p "$out/bin" "$share"
        /bin/ln -s ${stage.raw} "$out/bin/hex0"
        /bin/ln -s ${../hex0/hex0-amd64-darwin.hex0} "$share/hex0-amd64-darwin.hex0"
        /bin/ln -s ${../hex0/hex0-amd64-darwin.S} "$share/hex0-amd64-darwin.S"
        /bin/ln -s ${../hex0/README.md} "$share/README.hex0.md"
      ''
    ];
  };
  cc-arch-helper = helper "cc-arch-helper" "phase4-cc-arch-helper" ''
    . "$ROOT/scripts/build-m2-tool.sh"
    build_m2_tool phase4-cc-arch-helper -f \
      ${../bootstrap/phase4-amd64-cc-arch.c}
  '';
  macho-patcher = helper "macho-patcher" "macho-patcher" ''
    M1 --architecture amd64 --little-endian \
      -f "$SOURCES/amd64_defs.M1" -f ${../tools/macho-patcher.M1} -o patcher.hex2
    hex2 --architecture amd64 --little-endian --base-address 0x1000000 \
      -f "$SOURCES/MACHO-amd64.hex2" -f patcher.hex2 -o bin/macho-patcher
    /bin/sh "$ROOT/scripts/pad-macho.sh" bin/macho-patcher 16777216
    chmod +x bin/macho-patcher
  '';

  boot-patch = stage.tools;
  m2libc-darwin = subtree "darwin-minimal-bootstrap-m2libc" ../M2libc;
  mes-source = subtree "mes-source" "${stage.mes}/mes-source";
  mes-nyacc = subtree "nyacc" "${stage.mes}/nyacc";
  tinycc-bootstrappable-src = subtree "tinycc-upstream" ../vendor/tinycc-bootstrappable;
  tinycc-mes-src = subtree "tinycc-mes-source" "${stage.tinycc-m1}/tinycc-mes-src";
  gcc46-darwin-bootstrap-src = subtree "gcc46-darwin-bootstrap-src" "${stage.gcc46-frontends}/gcc46-darwin-bootstrap-src";
  tinycc-darwin-cc = subtree "tinycc-darwin-cc" "${stage.cc}/tcc-darwin-cc-root";
  bootstrap-gnumake = stage.make;
  coreutils-boot = stage.coreutils;
  gcc46-all-gcc = subtree "gcc46-all-gcc" "${stage.gcc46-frontends}/gcc46-all-gcc";
  gcc46-libgcc = subtree "gcc46-libgcc" "${stage.gcc46}/gcc46-libgcc";
  gcc46 = subtree "gcc46" "${stage.gcc46}/gcc46-bootstrap";
}
