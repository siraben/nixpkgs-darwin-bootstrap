# Evaluate this file directly, even in a checkout without a Nixpkgs input.
# The Intel recipes can run on Apple silicon only with x86_64-darwin support.
{
  system ? "x86_64-darwin",
  seedSystem ? system,
  seedTag ? "",
}:
let
  host = import ./host-tools.nix;
  upstream = import ../archives.nix;
  raw = import ../stage0-posix/hex0-raw.nix { inherit system seedSystem seedTag; };
  root = ../..;
  startsWith = prefix: string: builtins.substring 0 (builtins.stringLength prefix) string == prefix;
  source =
    name: paths:
    builtins.path {
      inherit name;
      path = root;
      filter =
        path: kind:
        let
          file = builtins.substring (builtins.stringLength (toString root) + 1) (-1) path;
        in
        builtins.any (
          p: p == file || startsWith (p + "/") file || (kind == "directory" && startsWith (file + "/") p)
        ) paths;
    };
  # Select the same ordered recipes and outputs that build.sh reads.
  rows = builtins.filter builtins.isString (
    builtins.split "\n" (builtins.readFile ../../steps/manifest)
  );
  parse =
    line:
    let
      parts = builtins.match "([^ #]+) +([^ ]+)( +(.+))?" line;
      outputs = builtins.elemAt parts 3;
    in
    assert parts != null;
    {
      script = builtins.head parts + ".sh";
      group = builtins.elemAt parts 1;
      outputs = if outputs == null then "" else outputs;
    };
  recipes = map parse (builtins.filter (s: s != "" && !startsWith "#" s) rows);
  stepsFor = group: builtins.filter (r: r.group == group) recipes;
  stage =
    name:
    {
      steps,
      files,
      parents ? [ ],
      tools ? [ ],
      seed ? "",
      archives ? [ ],
    }:
    derivation {
      inherit
        name
        system
        seed
        parents
        ;
      steps =
        assert steps != [ ];
        builtins.concatStringsSep "\n" (map (r: "${r.script} ${r.outputs}") steps);
      inputs = source "${name}-inputs" (
        files
        ++ [
          "scripts/run-bootstrap-step.sh"
          "scripts/sign-bootstrap-tools.sh"
        ]
        ++ (map (r: "steps/" + r.script) steps)
      );
      builder = "/bin/sh";
      args = [ ./builder.sh ];
      __impureHostDeps = host.files ++ tools;
      archives = map (file: upstream.${file}) archives;
    };

  m2 = [
    "sources/stage0-posix"
    "nix/M2libc/amd64"
    "scripts/pad-macho.sh"
  ];
  libcFiles = [
    "scripts/mescc-objects.sh"
    "scripts/mescc-environment.sh"
    "scripts/build-mescc-libc.sh"
    "scripts/mescc-libc-step.sh"
    "sources/mescc-libc-fixtures"
    "nix/mescc-libc/fixtures"
  ];
  # The first self-link and the installed driver both compile this libc.
  tinyccRuntime = [
    "scripts/link-tinycc-m1.sh"
    "sources/bootstrap-c/tinycc-sysv-libc.c"
    "nix/bootstrap/tinycc-sysv-libc.c"
    "sources/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
    "nix/bootstrap/tinycc-sysv-syscalls-amd64-darwin.M1"
  ];
  gccTools = host.driver ++ host.objects ++ host.configure;
  full = rec {
    tools = stage "darwin-stage0-tools" {
      seed = raw;
      steps = stepsFor "tools";
      files = m2 ++ [
        "scripts/build-m2-tool.sh"
        "scripts/check-boot-patch.sh"
        "scripts/check-cc-arch.sh"
        "sources/tools/macho-sign.c"
        "scripts/check-kaem.sh"
        "scripts/check-m1-split.sh"
        "sources/hex1_AMD64_darwin.hex0"
        "sources/hex2_AMD64_darwin.hex0"
        "sources/M0_AMD64_darwin_body.hex2"
        "sources/MACHO-amd64-catm-header.hex2"
        "sources/MACHO-amd64-lowdata.hex2"
        "sources/MACHO-amd64.hex2"
        "sources/amd64_byte_defs.M1"
        "sources/amd64_defs.M1"
        "sources/catm_AMD64_darwin_body.hex2"
        "sources/cc_arch-0-darwin.hex2"
        "sources/macho-patcher-m0.M1"
        "sources/tools/boot-patch.c"
        "sources/tools/m1-split.c"
        "nix/hex0/sources/hex1_AMD64_darwin.hex0"
        "nix/hex0/sources/hex2_AMD64_darwin.hex0"
        "nix/bootstrap/m1-split.c"
        "nix/tools/templates/MACHO-amd64-catm-header.hex2"
        "nix/tools/templates/MACHO-amd64-lowdata.hex2"
        "nix/tools/macho-patcher-m0.M1"
      ];
    };
    mes = stage "darwin-stage0-mes" {
      parents = [ tools ];
      tools = host.archives;
      archives = [
        "mes-0.28.tar.gz"
        "nyacc-4.0.0.tar.gz"
      ];
      steps = stepsFor "mes";
      files = m2 ++ [
        "scripts/tarball-sha256s.sh"
        "scripts/tarballs.txt"
        "sources/mes-darwin"
        "sources/mes-fixtures"
        "nix/mes-darwin/include"
        "nix/mes-darwin/lib"
        "nix/patches/mes-darwin-bootstrap.patch"
        "nix/mes/fixtures/m2-trivial.c"
      ];
    };
    libc = stage "darwin-stage0-libc" {
      parents = [ mes ];
      tools = host.mescc;
      steps = stepsFor "libc";
      files = libcFiles ++ [
        "scripts/build-libc-mini.sh"
        "scripts/build-libmescc.sh"
        "scripts/pad-macho.sh"
        "sources/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
      ];
    };
    libc-tcc = stage "darwin-stage0-libc-tcc" {
      parents = [ libc ];
      tools = host.mescc;
      steps = stepsFor "libc-tcc";
      files = libcFiles;
    };
    tinycc-m1 = stage "darwin-stage0-tinycc-m1" {
      parents = [ mes ];
      tools = host.mescc;
      steps = stepsFor "tinycc-m1";
      files = [
        "scripts/mescc-environment.sh"
        "scripts/mescc-tinycc.sh"
        "sources/tinycc"
        "nix/vendor/tinycc-bootstrappable"
        "nix/patches/tinycc-mes-bootstrap.patch"
        "nix/patches/tinycc-make-deps.patch"
      ];
    };
    tinycc = stage "darwin-stage0-tinycc" {
      parents = [
        tinycc-m1
        libc-tcc
      ];
      tools = host.objects;
      steps = stepsFor "tinycc";
      files =
        m2
        ++ tinyccRuntime
        ++ [
          "scripts/compile-tinycc.sh"
          "scripts/tinycc-generation.sh"
          "sources/bootstrap-c/hex2-data-relocs.c"
          "scripts/build-m2-tool.sh"
          "sources/tools/elf64-to-m1.c"
          "sources/tinycc-fixtures"
          "nix/bootstrap/elf64-to-m1.c"
          "nix/bootstrap/hex2-data-relocs.c"
        ];
    };
    coreutils = import ../coreutils { inherit system make; };
    gcc46-frontends = stage "darwin-stage0-gcc46-frontends" {
      parents = [ make ];
      tools = gccTools ++ host.archives;
      archives = [
        "gcc-4.6.4.tar.bz2"
        "gmp-4.3.2.tar.bz2"
        "mpfr-2.4.2.tar.bz2"
        "mpc-0.8.1.tar.gz"
      ];
      steps = stepsFor "gcc46-frontends";
      files = [
        "scripts/build-gcc46.sh"
        "scripts/unpack-gcc.sh"
        "scripts/boot-ranlib"
        "scripts/gcc-elf-tools.sh"
        "scripts/tarball-sha256s.sh"
        "scripts/tarballs.txt"
        "sources/gcc46-patches"
        "sources/gcc46-fixtures"
        "nix/gcc-4.6/fixtures"
        "nix/patches/gcc46-darwin-bootstrap-host.patch"
        "nix/patches/gcc46-darwin-macho-driver.patch"
        "nix/patches/gcc46-genconditions-tcc-safe.patch"
        "nix/patches/gcc-4.6/prepare-source.patch"
      ];
    };
    gcc46 = stage "darwin-stage0-gcc46" {
      parents = [ gcc46-frontends ];
      tools = gccTools;
      steps = stepsFor "gcc46";
      files = [
        "scripts/boot-ranlib"
        "scripts/gcc-elf-tools.sh"
        "scripts/build-gcc46-libstdcxx.sh"
        "sources/gcc46-scripts/phase36-bootstrap-as.c"
        "sources/gcc46-scripts/phase36-libgcc.sh"
        "sources/gcc46-scripts/phase36-xgcc-wrapper.sh"
        "sources/gcc46-scripts/phase37-driver.sh"
        "sources/gcc46-scripts/gxx-bootstrap-wrapper.sh"
        "nix/scripts/gcc-4.6/bootstrap-as.c"
        "nix/scripts/gcc-4.6/libgcc.sh"
        "nix/scripts/gcc-4.6/xgcc-wrapper.sh"
        "nix/scripts/gcc-4.6/driver.sh"
        "nix/scripts/gcc-4.6/gxx-bootstrap-wrapper.sh"
      ];
    };
    make = stage "darwin-stage0-make" {
      parents = [ cc ];
      tools = host.driver ++ host.archives;
      steps = stepsFor "make";
      archives = [ "make-4.4.1.tar.gz" ];
      files = [
        "scripts/build-gnumake.sh"
        "scripts/tarball-sha256s.sh"
        "scripts/tarballs.txt"
        "sources/gnumake"
        "nix/gnumake/fixtures/default-bootstrap-smoke.mk"
        "nix/patches/gnumake-4.4.1-bootstrap.patch"
      ];
    };
    cc = stage "darwin-stage0-cc" {
      parents = [ tinycc ];
      tools = host.driver;
      steps = stepsFor "cc";
      files = tinyccRuntime ++ [
        "scripts/build-tinycc-tools.sh"
        "scripts/check-m1-split.sh"
        "scripts/check-tinycc-driver.sh"
        "scripts/check-tinycc-tools.sh"
        "scripts/pad-macho.sh"
        "sources/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
        "sources/stage0-posix/M2libc/bootstrappable.c"
        "sources/stage0-posix/M2libc/bootstrappable.h"
        "sources/stage0-posix/mescc-tools/hex2.c"
        "sources/stage0-posix/mescc-tools/hex2.h"
        "sources/stage0-posix/mescc-tools/hex2_globals.h"
        "sources/stage0-posix/mescc-tools/hex2_linker.c"
        "sources/stage0-posix/mescc-tools/hex2_word.c"
        "sources/tcc-darwin"
        "sources/tinycc-fixtures/crt1.M1"
        "sources/tools"
        "nix/bootstrap/elf64-to-m1.c"
        "nix/bootstrap/headers/tcc-darwin-bootstrap"
        "nix/bootstrap/m1-split.c"
        "nix/scripts/tinycc/crt1-tcc-sysv.M1"
        "nix/scripts/tinycc/selftest"
        "nix/scripts/tinycc/tcc-darwin-cc.sh"
      ];
    };
  };
in
{ inherit raw; } // (if system == "x86_64-darwin" then full else import ./aarch64 { inherit raw; })
