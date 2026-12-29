# Compile and run the same release with each compiler. The two bootstrap
# passes must agree byte for byte. Nixpkgs adds its own compiler and linker
# flags, so the independent reference has a separate expected hash.
{
  bootstrap-gnumake,
  cctools-ar,
  darwin,
  darwinBuildTools,
  gcc,
  gcc_latest,
  gcc-latest,
  gcc-latest-strict,
  gnuHelloTarball,
  gnuHelloVersion,
  gnumake,
  hostPlatform,
  runCommand,
  stdenv,
  ...
}:
let
  referenceTools =
    wrapper:
    import ./scripts/darwin/reference-gcc.nix {
      inherit
        darwin
        darwinBuildTools
        wrapper
        gnumake
        runCommand
        stdenv
        ;
    };

  buildHello =
    {
      name,
      compiler,
      reference ? false,
    }:
    let
      make = if reference then compiler else bootstrap-gnumake;
      archive = if reference then "${darwinBuildTools.tools}/cctools" else "${cctools-ar}/bin";
      # The chain's ar leaves the index to the following ranlib command.
      arFlags = if reference then "rc" else "rcS";
      options = if reference then { hardeningDisable = [ "fortify" ]; } else { };
    in
    if hostPlatform.isx86_64 then
      runCommand "darwin-minimal-bootstrap-gnu-hello-${gnuHelloVersion}-${name}" options ''
        ${darwinBuildTools.setup}
        tar -xf ${gnuHelloTarball}
        mkdir build
        cd build

        export PATH="${compiler}/bin:${archive}:$PATH"
        export CC="${compiler}/bin/gcc"
        export AR="${archive}/ar"
        export RANLIB="${archive}/ranlib"
        export CFLAGS="-O2 -g0"
        ${
          if reference then
            ''
              export COMPILER_PATH=${compiler}/libexec
              export NIX_HARDENING_ENABLE=
              export CFLAGS="$CFLAGS -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0"
            ''
          else
            ''
              export CXX="${compiler}/bin/g++"
              export CXXFLAGS="$CFLAGS"
            ''
        }

        if ! ../hello-${gnuHelloVersion}/configure --disable-nls --prefix="$out" \
          >configure.stdout 2>configure.stderr; then
          tail -n 50 configure.stdout configure.stderr config.log >&2
          exit 1
        fi
        if ! ${make}/bin/make -j"''${NIX_BUILD_CORES:-1}" ARFLAGS=${arFlags} \
          >make.stdout 2>make.stderr; then
          tail -n 50 make.stdout make.stderr >&2
          exit 1
        fi

        ./hello >hello.stdout
        ./hello --version >version.stdout
        ./hello --help >help.stdout
        grep -qx 'Hello, world!' hello.stdout
        grep -q 'GNU Hello' version.stdout
        grep -q 'Usage:' help.stdout

        share="$out/share/darwin-bootstrap"
        mkdir -p "$out/bin" "$share"
        cp ./hello "$out/bin/hello"
        cp configure.stdout configure.stderr hello.stdout version.stdout help.stdout "$share/"
        ${
          if reference then
            ''
              printf 'nixpkgs_gcc_version=%s\n' "$("$CC" -dumpversion)" >"$share/compiler.txt"
            ''
          else
            ""
        }
        sha256sum "$out/bin/hello" | tee "$share/hello.sha256"
      ''
    else
      null;

  gnu-hello-gcc-latest-bootstrap = buildHello {
    name = "gcc-latest";
    compiler = gcc-latest;
  };
  gnu-hello-gcc-latest-strict = buildHello {
    name = "gcc-latest-strict";
    compiler = gcc-latest-strict;
  };
  # Nixpkgs publishes the default GCC for Intel Darwin. Leave its
  # gcc_latest variant as an explicit, potentially source-built comparison.
  gnu-hello-nixpkgs-gcc = buildHello {
    name = "nixpkgs-gcc";
    compiler = referenceTools gcc;
    reference = true;
  };
  gnu-hello-nixpkgs-gcc-latest = buildHello {
    name = "nixpkgs-gcc-latest";
    compiler = referenceTools gcc_latest;
    reference = true;
  };

  gnu-hello-hash-comparison =
    if hostPlatform.isx86_64 then
      runCommand "darwin-minimal-bootstrap-gnu-hello-hash-comparison" { } ''
        ${darwinBuildTools.setup}
        expected_bootstrap=0854f4ab9cf255a37ddfb6251198164e6f14f3606239c963d2530f77e257f90a
        expected_nixpkgs=acc078015e0018f06fa99c9695bd087bf2603a6694b51d02c9feba807b108edb
        mkdir -p "$out/share/darwin-bootstrap"
        bootstrap_hash=$(sha256sum ${gnu-hello-gcc-latest-bootstrap}/bin/hello | cut -d' ' -f1)
        strict_hash=$(sha256sum ${gnu-hello-gcc-latest-strict}/bin/hello | cut -d' ' -f1)
        nixpkgs_hash=$(sha256sum ${gnu-hello-nixpkgs-gcc}/bin/hello | cut -d' ' -f1)
        {
          printf 'bootstrap=%s\n' "$bootstrap_hash"
          printf 'strict=%s\n' "$strict_hash"
          printf 'nixpkgs_gcc=%s\n' "$nixpkgs_hash"
          printf 'bootstrap_strict_equal=%s\n' "$([ "$bootstrap_hash" = "$strict_hash" ] && echo yes || echo no)"
          printf 'strict_nixpkgs_equal=%s\n' "$([ "$strict_hash" = "$nixpkgs_hash" ] && echo yes || echo no)"
          printf 'bootstrap_baseline_match=%s\n' "$([ "$strict_hash" = "$expected_bootstrap" ] && echo yes || echo no)"
          printf 'nixpkgs_baseline_match=%s\n' "$([ "$nixpkgs_hash" = "$expected_nixpkgs" ] && echo yes || echo no)"
          cat ${gnu-hello-nixpkgs-gcc}/share/darwin-bootstrap/compiler.txt
        } > "$out/share/darwin-bootstrap/hello-hashes.txt"
        cat "$out/share/darwin-bootstrap/hello-hashes.txt"

        fail=0
        if ! cmp ${gnu-hello-gcc-latest-bootstrap}/bin/hello ${gnu-hello-gcc-latest-strict}/bin/hello; then
          echo "GNU Hello differs between bootstrap ($bootstrap_hash) and strict ($strict_hash)" >&2
          fail=1
        fi
        if [ "$strict_hash" != "$expected_bootstrap" ]; then
          echo "Expected bootstrap hash $expected_bootstrap, got $strict_hash" >&2
          fail=1
        fi
        if [ "$nixpkgs_hash" != "$expected_nixpkgs" ]; then
          echo "Expected Nixpkgs hash $expected_nixpkgs, got $nixpkgs_hash" >&2
          fail=1
        fi
        [ "$fail" = 0 ] || exit 1
      ''
    else
      null;
in
{
  inherit
    gnu-hello-gcc-latest-bootstrap
    gnu-hello-gcc-latest-strict
    gnu-hello-nixpkgs-gcc
    gnu-hello-nixpkgs-gcc-latest
    gnu-hello-hash-comparison
    ;
}
