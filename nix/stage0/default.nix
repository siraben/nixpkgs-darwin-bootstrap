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
    "scripts/build-m2-tool.sh"
    "sources/stage0-posix/M2-Planet"
    "sources/stage0-posix/M2libc"
    "sources/stage0-posix/mescc-tools"
    "nix/M2libc/amd64"
    "nix/M2libc/Darwin/bootstrap.c"
    "scripts/pad-macho.sh"
    "scripts/link-hex2.sh"
  ];
  libcFiles = [
    "scripts/mescc-objects.sh"
    "scripts/mescc-environment.sh"
    "scripts/build-mescc-libc.sh"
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
      tools = host.checks;
      steps = stepsFor "tools";
      files = m2 ++ [
        "scripts/check-boot-patch.sh"
        "scripts/check-cc-arch.sh"
        "sources/tools/sha256.h"
        "sources/tools/code-directory.h"
        "sources/tools/macho-sign.c"
        "scripts/check-kaem.sh"
        "scripts/check-m1-split.sh"
        "sources/hex1_AMD64_darwin.hex0"
        "sources/hex2_AMD64_darwin.hex1"
        "sources/M0_AMD64_darwin_body.hex2"
        "sources/MACHO-amd64.hex2"
        "sources/amd64_defs.M1"
        "sources/catm_AMD64_darwin.hex2"
        "sources/cc_amd64_darwin.M1"
        "sources/macho-patcher.M1"
        "sources/tools/boot-patch.c"
        "sources/tools/boot-sha256.c"
        "sources/tools/m1-split.c"
        "nix/hex0/sources/hex1_AMD64_darwin.hex0"
        "nix/hex0/sources/hex2_AMD64_darwin.hex1"
        "nix/bootstrap/m1-split.c"
        "nix/tools/macho-patcher.M1"
      ];
    };
    expand-response-params =
      derivation {
        name = "darwin-stage0-expand-response-params";
        inherit system tools;
        inherit (tools) inputs;
        src = ./expand-response-params.c;
        builder = "/bin/sh";
        args = [ ./intel-expand.sh ];
        __impureHostDeps = host.files ++ host.checks;
      }
      // {
        meta.mainProgram = "expand-response-params";
      };
    mes = stage "darwin-stage0-mes" {
      parents = [ tools ];
      tools = host.checks ++ host.archives;
      archives = [
        "mes-0.28.tar.gz"
        "nyacc-4.0.0.tar.gz"
      ];
      steps = stepsFor "mes";
      files = m2 ++ [
        "scripts/replay-ports.sh"
        "nix/patches/stage0"
        "nix/hex0/sources/hex1_AMD64_darwin.hex0"
        "nix/hex0/sources/hex2_AMD64_darwin.hex1"
        "nix/M2libc/aarch64/libc-core-Darwin.M1"
        "nix/stage0/aarch64/cc.M1"
        "nix/stage0/aarch64/runtime.M1"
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
      tools = host.checks ++ host.mescc;
      steps = stepsFor "libc";
      files = libcFiles ++ [
        "scripts/link-hex2.sh"
        "scripts/pad-macho.sh"
        "sources/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
      ];
    };
    libc-tcc = stage "darwin-stage0-libc-tcc" {
      parents = [ libc ];
      tools = host.checks ++ host.mescc;
      steps = stepsFor "libc-tcc";
      files = libcFiles;
    };
    tinycc-m1 = stage "darwin-stage0-tinycc-m1" {
      parents = [ mes ];
      tools = host.checks ++ host.mescc;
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
      tools = host.checks ++ host.objects;
      steps = stepsFor "tinycc";
      files =
        m2
        ++ tinyccRuntime
        ++ [
          "nix/bootstrap/headers/tcc-darwin-bootstrap/setjmp.h"
          "sources/tcc-darwin/headers"
          "scripts/check-tinycc.sh"
          "scripts/compile-tinycc.sh"
          "scripts/tinycc-generation.sh"
          "sources/tools/elf64-to-m1.c"
          "sources/tinycc-fixtures"
          "nix/bootstrap/elf64-to-m1.c"
        ];
    };
    coreutils = import ../coreutils { inherit system make; };
    byacc = import ../byacc { inherit system text-tools; };
    file-tools = import ../file-tools {
      inherit
        system
        text-tools
        byacc
        coreutils
        ;
    };
    bash = import ../bash {
      inherit
        system
        text-tools
        byacc
        coreutils
        file-tools
        ;
    };
    text-tools = stage "darwin-stage0-text-tools" {
      parents = [ make ];
      tools = host.driver ++ host.archives;
      steps = stepsFor "text-tools";
      archives = [
        "sed-4.0.9.tar.gz"
        "grep-2.4.tar.gz"
        "oyacc-6.6.tar.gz"
        "gawk-3.0.4.tar.gz"
      ];
      files = [
        "scripts/tarball-sha256s.sh"
        "scripts/tarballs.txt"
        "sources/text-tools"
      ];
    };
    gcc46-frontends = stage "darwin-stage0-gcc46-frontends" {
      parents = [ text-tools ];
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
        "scripts/build-gcc46-libgcc.sh"
        "sources/gcc46-scripts/bootstrap-as.c"
        "sources/gcc46-scripts/elf-as.sh"
        "sources/gcc46-scripts/elf-driver.sh"
      ];
    };
    make = stage "darwin-stage0-make" {
      parents = [ cc ];
      tools = host.checks ++ host.driver ++ host.archives;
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
      tools = host.checks ++ host.driver;
      steps = stepsFor "cc";
      files = tinyccRuntime ++ [
        "scripts/build-tinycc-tools.sh"
        "scripts/link-hex2.sh"
        "scripts/check-m1-split.sh"
        "scripts/check-tinycc-driver.sh"
        "scripts/check-tinycc-tools.sh"
        # Step 43 still links the layout tool with the fixed-size header.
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
