# Build GCC's arithmetic libraries with the first compiler of the same
# release. Its successor links these archives instead of building them
# inside the GCC source tree.
{
  runCommand,
  lib,
  cctools-ar,
  gccTools,
  gcc-latest,
  gccModernGmpTarball,
  gccModernGmpVersion,
  gccModernMpfrTarball,
  gccModernMpfrVersion,
  gccModernMpcTarball,
  gccModernMpcVersion,
  gccModernIslTarball,
  gccModernIslVersion,
  ...
}:
let
  library =
    {
      name,
      version,
      tarball,
      host ? "x86_64-apple-darwin",
      flags ? [ ],
      dependencies ? [ ],
      build,
    }:
    let
      # ISL spells the same configure option --with-gmp-prefix.
      suffix = lib.optionalString (name == "isl") "-prefix";
      configure = map (dep: "--with-${dep}${suffix}=${libraries.${dep}}") dependencies;
      includes = map (dep: "-I${libraries.${dep}}/include") dependencies;
      archives = map (dep: "${libraries.${dep}}/lib/lib${dep}.a") dependencies;
    in
    runCommand "${name}-${version}" { } ''
      ${gccTools}
      export CC=${gcc-latest}/bin/gcc CXX=${gcc-latest}/bin/g++
      ${import ../cctools/use.nix "${cctools-ar}/bin"}
      export NM="$cctools/nm"
      export CFLAGS="-O2 -g0 -std=gnu99" CXXFLAGS="-O2 -g0"
      # ISL checks for a separate compiler for its generators.
      export CC_FOR_BUILD="$CC" CFLAGS_FOR_BUILD="$CFLAGS"

      tar -xf ${tarball}
      cd ${name}-${version}
      ./configure --prefix="$out" \
        --build=${host} --host=${host} \
        --enable-static --disable-shared --disable-dependency-tracking \
        ${lib.escapeShellArgs (flags ++ configure)}

      ${build}

      # Compile outside the build tree. Only installed headers and archives
      # are available to this client. Static link order matters for MPC.
      cd ..
      "$CC" -I"$out/include" ${lib.escapeShellArgs includes} \
        ${./fixtures + "/${name}-smoke.c"} "$out/lib/lib${name}.a" \
        ${lib.escapeShellArgs archives} \
        -o smoke
      ./smoke
    '';

  # Recursive targets in these releases enter tests, manuals and demos by
  # default. Request just the library subdirectories on both passes.
  subdirs = dirs: ''
    "$MAKE" -j"$NIX_BUILD_CORES" SUBDIRS="${dirs}"
    "$MAKE" SUBDIRS="${dirs}" install
  '';

  gmp = library {
    name = "gmp";
    version = gccModernGmpVersion;
    tarball = gccModernGmpTarball;
    # Match GCC's Makefile.def. On x86_64 GMP still probes for m4
    # for its benchmark cycle counter even with --disable-assembly.
    # Use the same CPU on both sides so feature checks can still run.
    host = "none-apple-darwin";
    flags = [ "--with-pic" ];
    build = subdirs "mpn mpz mpq mpf printf scanf rand";
  };

  mpfr = library {
    name = "mpfr";
    version = gccModernMpfrVersion;
    tarball = gccModernMpfrTarball;
    dependencies = [ "gmp" ];
    build = subdirs "src";
  };

  mpc = library {
    name = "mpc";
    version = gccModernMpcVersion;
    tarball = gccModernMpcTarball;
    dependencies = [
      "mpfr"
      "gmp"
    ];
    build = subdirs "src";
  };

  isl = library {
    name = "isl";
    version = gccModernIslVersion;
    tarball = gccModernIslTarball;
    dependencies = [ "gmp" ];
    build = ''
      # libisl.la omits the dependency on the generated version header.
      "$MAKE" gitversion.h
      "$MAKE" -j"$NIX_BUILD_CORES" libisl.la
      "$MAKE" install-libLTLIBRARIES install-nodist_pkgincludeHEADERS \
        install-pkgincludeHEADERS install-pkgconfigDATA
    '';
  };
  libraries = {
    inherit
      gmp
      mpfr
      mpc
      isl
      ;
  };
in
libraries
