# Evaluate this file directly, even in a checkout without a Nixpkgs input.
# The Intel recipes can run on Apple silicon only with x86_64-darwin support.
{
  system ? "x86_64-darwin",
  seedSystem ? system,
}:
let
  host = import ./host-tools.nix;
  upstream = import ./archives.nix;
  raw = import ../stage0-posix/hex0-raw.nix { inherit system seedSystem; };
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
        steps
        seed
        parents
        ;
      inputs = source "${name}-inputs" (files ++ (map (s: "steps/" + s) steps));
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
    "scripts/build-mescc-libc.sh"
    "scripts/mescc-libc-step.sh"
    "sources/mescc-libc-fixtures"
    "nix/mescc-libc/fixtures"
  ];
  gccTools = host.driver ++ host.objects ++ host.configure;
  full = rec {
    tools = stage "darwin-stage0-tools" {
      seed = raw;
      steps = [
        "02-hex1.sh"
        "03-hex2.sh"
        "04-catm.sh"
        "05-m0.sh"
        "06-macho-patcher-early.sh"
        "07-cc-arch.sh"
        "08-m2.sh"
        "09-blood-elf-macho.sh"
        "10-m1-0.sh"
        "11-hex2-1.sh"
        "12-m1.sh"
        "13-hex2-linker.sh"
        "14-kaem.sh"
        "14b-boot-patch.sh"
        "14c-m1-split.sh"
      ];
      files = m2 ++ [
        "scripts/build-m2-tool.sh"
        "scripts/check-cc-arch.sh"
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
        "mes-0.27.1.tar.gz"
        "nyacc-1.09.1.tar.gz"
      ];
      steps = [
        "15-mes-source.sh"
        "16-m2-planet.sh"
        "17-mes-m2-probe.sh"
        "18-mes-m2.sh"
        "19-nyacc.sh"
        "20-mescc-trivial.sh"
      ];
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
      steps = [
        "21-libc-mini.sh"
        "24-libmescc.sh"
        "25-libc.sh"
      ];
      files = libcFiles ++ [
        "scripts/pad-macho.sh"
        "sources/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
      ];
    };
    libc-tcc = stage "darwin-stage0-libc-tcc" {
      parents = [ libc ];
      tools = host.mescc;
      steps = [ "26-libc-tcc.sh" ];
      files = libcFiles;
    };
    tinycc-m1 = stage "darwin-stage0-tinycc-m1" {
      parents = [ mes ];
      tools = host.mescc;
      steps = [
        "22-tinycc-source.sh"
        "23-tinycc-mescc-m1.sh"
      ];
      files = [
        "scripts/mescc-tinycc.sh"
        "sources/tinycc"
        "nix/vendor/tinycc-bootstrappable"
        "nix/patches/tinycc-mes-bootstrap.patch"
      ];
    };
    tinycc = stage "darwin-stage0-tinycc" {
      parents = [
        tinycc-m1
        libc-tcc
      ];
      tools = host.objects;
      steps = [
        "27-tinycc-mescc-link.sh"
        "28-tinycc-compile.sh"
        "29-tinycc-self-object.sh"
        "30-elf64-to-m1.sh"
        "31-tinycc-elf-to-macho.sh"
        "32-tinycc-self-m1.sh"
        "33-tinycc-sysv-libc.sh"
        "34-hex2-data-relocs.sh"
        "35-tinycc-self-link.sh"
        "36-tinycc-self-compile.sh"
        "37-tinycc-boot1-object.sh"
        "38-tinycc-boot1-link.sh"
        "39-tinycc-boot2-object.sh"
        "40-tinycc-boot2-link.sh"
        "41-tinycc-boot3-object.sh"
        "42-tinycc-boot3-link.sh"
        "43-m1-to-hex2.sh"
      ];
      files = m2 ++ [
        "scripts/compile-tinycc.sh"
        "scripts/link-tinycc-m1.sh"
        "scripts/tinycc-generation.sh"
        "sources/bootstrap-c"
        "scripts/build-m2-tool.sh"
        "sources/tools/elf64-to-m1.c"
        "sources/tinycc-fixtures"
        "nix/bootstrap/elf64-to-m1.c"
        "nix/bootstrap/hex2-data-relocs.c"
        "nix/bootstrap/m1-to-hex2.c"
        "nix/bootstrap/tinycc-sysv-libc.c"
        "nix/bootstrap/tinycc-sysv-syscalls-amd64-darwin.M1"
        "nix/tinycc/fixtures"
      ];
    };
    gcc46-frontends = stage "darwin-stage0-gcc46-frontends" {
      parents = [ make ];
      tools = gccTools ++ host.archives;
      archives = [
        "gcc-4.6.4.tar.bz2"
        "gmp-4.3.2.tar.bz2"
        "mpfr-2.4.2.tar.bz2"
        "mpc-0.8.1.tar.gz"
      ];
      steps = [
        "46-gcc46-source.sh"
        "47-gcc46-darwin-src.sh"
        "48-gcc46-all-gcc.sh"
      ];
      files = [
        "scripts/build-gcc46.sh"
        "scripts/boot-ranlib"
        "scripts/tarball-sha256s.sh"
        "scripts/tarballs.txt"
        "sources/gcc46-patches"
        "sources/gcc46-fixtures"
        "sources/gcc46-scripts/phase35-prepare-source.sh"
        "nix/gcc-4.6/fixtures"
        "nix/patches/gcc46-darwin-bootstrap-host.patch"
        "nix/patches/gcc46-darwin-macho-driver.patch"
        "nix/patches/gcc46-genconditions-tcc-safe.patch"
        "nix/patches/gcc-4.6/prepare-source.patch"
        "nix/scripts/gcc-4.6/prepare-source.sh"
      ];
    };
    gcc46 = stage "darwin-stage0-gcc46" {
      parents = [ gcc46-frontends ];
      tools = gccTools;
      steps = [
        "49-gcc46-libgcc.sh"
        "50-gcc46-bootstrap.sh"
        "52-gcc46-cxx-install.sh"
        "52b-gcc46-libstdcxx.sh"
      ];
      files = [
        "scripts/boot-ranlib"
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
      steps = [ "45-gnumake.sh" ];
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
      steps = [
        "43b-tinycc-tools.sh"
        "44-tinycc-darwin-cc.sh"
        "44b-boot-ar.sh"
        "44c-m1-split.sh"
        "44d-select-members.sh"
        "44e-ctor-table.sh"
        "44f-macho-layout.sh"
        "44g-synth-inject.sh"
      ];
      files = [
        "scripts/build-tinycc-tools.sh"
        "scripts/check-m1-split.sh"
        "scripts/check-tinycc-driver.sh"
        "scripts/check-tinycc-tools.sh"
        "scripts/link-tinycc-m1.sh"
        "scripts/pad-macho.sh"
        "scripts/rebuild-tinycc-tool.sh"
        "scripts/sign-bootstrap-tools.sh"
        "sources/bootstrap-c/tinycc-sysv-libc.c"
        "sources/bootstrap-c/tinycc-sysv-syscalls-amd64-darwin.M1"
        "sources/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2"
        "sources/tcc-darwin"
        "sources/tinycc-fixtures/boot1-link-crt1-tcc-sysv.M1"
        "sources/tools"
        "nix/bootstrap/elf64-to-m1.c"
        "nix/bootstrap/headers/tcc-darwin-bootstrap"
        "nix/bootstrap/m1-split.c"
        "nix/bootstrap/tinycc-sysv-libc.c"
        "nix/bootstrap/tinycc-sysv-syscalls-amd64-darwin.M1"
        "nix/scripts/tinycc/crt1-tcc-sysv.M1"
        "nix/scripts/tinycc/selftest"
        "nix/scripts/tinycc/tcc-darwin-cc.sh"
        "nix/tinycc/fixtures/boot1-link-crt1-tcc-sysv.M1"
      ];
    };
  };
in
{ inherit raw; } // (if system == "x86_64-darwin" then full else import ./aarch64 { inherit raw; })
