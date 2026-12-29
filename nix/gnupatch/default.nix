# The early patcher suffices for all compiler sources. Build GNU patch
# as an independent consumer of the first modern GCC and GNU Make.
{
  bootstrap-gnumake,
  darwinBuildTools,
  gcc10,
  gnupatchVersion,
  gnupatchTarball,
  runCommand,
  ...
}:
runCommand "gnupatch-${gnupatchVersion}" { } ''
  ${darwinBuildTools.setup}
  tar -xf ${gnupatchTarball}
  cd patch-${gnupatchVersion}

  # Debug links would run dsymutil, outside the bootstrap.
  export CC=${gcc10}/bin/gcc CFLAGS="-O2 -g0"
  export AR=${darwinBuildTools.tools}/cctools/ar
  export RANLIB=${darwinBuildTools.tools}/cctools/ranlib
  export MAKE=${bootstrap-gnumake}/bin/make
  ./configure --prefix="$out"
  "$MAKE" -j"$NIX_BUILD_CORES"

  install -Dm755 src/patch "$out/bin/patch"
  "$out/bin/patch" --version | grep -F 'GNU patch ${gnupatchVersion}'
  printf 'a\n' >patch-smoke-file
  "$out/bin/patch" -p0 <${./fixtures/default-patch-smoke.diff}
  printf 'b\n' >expected
  cmp expected patch-smoke-file
''
