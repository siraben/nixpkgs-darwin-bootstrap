# Compile and run the same release with each compiler. The two bootstrap
# passes must agree byte for byte. Nixpkgs adds its own compiler and linker
# flags, so the independent reference has a separate expected hash.
{
  bootstrap-gnumake,
  cctools-ar,
  darwin,
  darwinBuildTools,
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
  referenceTools = import ./scripts/darwin/reference-gcc.nix {
    inherit
      darwin
      darwinBuildTools
      gcc_latest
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
      make = if reference then referenceTools else bootstrap-gnumake;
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
              printf 'nixpkgs_gcc_latest_version=%s\n' "$("$CC" -dumpversion)" >"$share/compiler.txt"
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
  gnu-hello-nixpkgs-gcc-latest = buildHello {
    name = "nixpkgs-gcc-latest";
    compiler = referenceTools;
    reference = true;
  };

  gnu-hello-hash-comparison =
    if hostPlatform.isx86_64 then
      runCommand "darwin-minimal-bootstrap-gnu-hello-hash-comparison" { } ''
        ${darwinBuildTools.setup}
        expected_bootstrap=0854f4ab9cf255a37ddfb6251198164e6f14f3606239c963d2530f77e257f90a
        expected_nixpkgs=f23f901be1f6c913487bfc939364f746127357805c0ccbe2a922c7c6b793f417
        mkdir -p "$out/share/darwin-bootstrap"
        phase46_hash=$(sha256sum ${gnu-hello-gcc-latest-bootstrap}/bin/hello | cut -d' ' -f1)
        phase47_hash=$(sha256sum ${gnu-hello-gcc-latest-strict}/bin/hello | cut -d' ' -f1)
        nixpkgs_hash=$(sha256sum ${gnu-hello-nixpkgs-gcc-latest}/bin/hello | cut -d' ' -f1)
        {
          printf 'phase46_gcc_latest=%s\n' "$phase46_hash"
          printf 'phase47_gcc_latest_strict=%s\n' "$phase47_hash"
          printf 'nixpkgs_gcc_latest=%s\n' "$nixpkgs_hash"
          printf 'phase46_phase47_equal=%s\n' "$([ "$phase46_hash" = "$phase47_hash" ] && echo yes || echo no)"
          printf 'phase47_nixpkgs_equal=%s\n' "$([ "$phase47_hash" = "$nixpkgs_hash" ] && echo yes || echo no)"
          printf 'bootstrap_baseline_match=%s\n' "$([ "$phase47_hash" = "$expected_bootstrap" ] && echo yes || echo no)"
          printf 'nixpkgs_baseline_match=%s\n' "$([ "$nixpkgs_hash" = "$expected_nixpkgs" ] && echo yes || echo no)"
          cat ${gnu-hello-nixpkgs-gcc-latest}/share/darwin-bootstrap/compiler.txt
        } > "$out/share/darwin-bootstrap/hello-hashes.txt"
        cat "$out/share/darwin-bootstrap/hello-hashes.txt"

        fail=0
        if ! cmp ${gnu-hello-gcc-latest-bootstrap}/bin/hello ${gnu-hello-gcc-latest-strict}/bin/hello; then
          echo "GATE FAIL: phase46 ($phase46_hash) != phase47 strict ($phase47_hash)" >&2
          fail=1
        fi
        if [ "$phase47_hash" != "$expected_bootstrap" ]; then
          echo "GATE FAIL: bootstrap hello hash ($phase47_hash) != pinned baseline ($expected_bootstrap)" >&2
          fail=1
        fi
        if [ "$nixpkgs_hash" != "$expected_nixpkgs" ]; then
          echo "GATE FAIL: nixpkgs reference hash ($nixpkgs_hash) != pinned baseline ($expected_nixpkgs)" >&2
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
    gnu-hello-nixpkgs-gcc-latest
    gnu-hello-hash-comparison
    ;
}
