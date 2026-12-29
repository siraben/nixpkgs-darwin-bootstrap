{
  runCommand,
  darwinBuildTools,
  coreutilsVersion,
  coreutilsTarball,
  coreutilsMakefile,
  coreutilsPatches,
  tinycc-darwin-cc,
  bootstrap-gnumake,
  boot-patch,
  ...
}:
runCommand "coreutils-${coreutilsVersion}" { inherit coreutilsPatches; } ''
    ${darwinBuildTools.setup}
    mkdir -p $out/bin $out/share/darwin-bootstrap

    tar -xzf ${coreutilsTarball}
    cd coreutils-${coreutilsVersion}

    # live-bootstrap adds mbstate_t.h. Supply the empty input file so
    # boot-patch only needs to support modifications to existing files.
    : > lib/mbstate_t.h
    for patch_file in $coreutilsPatches; do
      ${boot-patch}/bin/boot-patch -p1 < "$patch_file"
    done
    # The natural-language date grammar needs Bison. Keep numeric UTC
    # timestamps and reject -d instead of silently using the epoch.
    ${boot-patch}/bin/boot-patch -p0 < ${../patches/coreutils-touch.patch}
    ${boot-patch}/bin/boot-patch -p0 < ${../patches/coreutils-hash-no-float.patch}

    : > config.h
    cp lib/fnmatch_.h lib/fnmatch.h
    cp lib/ftw_.h lib/ftw.h
    cp lib/search_.h lib/search.h
    rm src/dircolors.h

    {
      echo 'include ${coreutilsMakefile}'
      for source in src/*.c lib/*.c; do
        object="''${source%.c}.o"
        printf '%s: %s\n' "$object" "$source"
        printf '\t$(CC) $(CFLAGS) -c -o $@ $<\n\n'
      done
    } > bootstrap-coreutils.mk

    export CC=${tinycc-darwin-cc}/bin/tcc-darwin-cc
    export TCC_DARWIN_CACHE_DIR="$PWD/archive-cache"
    MAKEFLAGS= ${bootstrap-gnumake}/bin/make -f bootstrap-coreutils.mk \
      CC="$CC -I lib -DNULL=0 -D_GNU_SOURCE=1 -DHAVE_SYS_TYPES_H=1 -DFILESYSTEM_PREFIX_LEN\(Filename\)=0 -DISSLASH\(C\)=\(\(C\)==47\)" \
      AR=${tinycc-darwin-cc}/libexec/boot-ar \
      PREFIX="$out" \
      > coreutils-build.stdout \
      2> coreutils-build.stderr || {
        tail -n 30 coreutils-build.stdout coreutils-build.stderr >&2
        exit 1
      }

    ./src/echo "Hello coreutils!" > coreutils-smoke.stdout 2> coreutils-smoke.stderr
    grep -q "Hello coreutils!" coreutils-smoke.stdout

    MAKEFLAGS= ${bootstrap-gnumake}/bin/make -f bootstrap-coreutils.mk install \
      PREFIX="$out" \
      > coreutils-install.stdout \
      2> coreutils-install.stderr || {
        tail -n 30 coreutils-install.stdout coreutils-install.stderr >&2
        exit 1
      }

    # Make the freshly built install responsible for the executable bits.
    for program in "$out"/bin/*; do
      test -x "$program"
    done
    "$out/bin/touch" -t 200002291234.56 leap-day
    test "$(stat -c %Y leap-day)" = 951827696
    if "$out/bin/touch" -d tomorrow leap-day 2>touch-error; then
      exit 1
    fi
    grep -Fq 'use -t' touch-error
    test "$(stat -c %Y leap-day)" = 951827696

    "$out/bin/echo" "Hello installed coreutils!" \
      > coreutils-installed-smoke.stdout \
      2> coreutils-installed-smoke.stderr
    grep -q "Hello installed coreutils!" coreutils-installed-smoke.stdout

    # RFC 1321 vectors exercise the installed formatter as well as the digest.
    # An echo-only smoke cannot detect lost leading zeroes in hexadecimal bytes.
    : > coreutils-md5-empty.input
    printf abc > coreutils-md5-abc.input
    "$out/bin/md5sum" coreutils-md5-empty.input coreutils-md5-abc.input \
      > coreutils-installed-md5.stdout
    cat > coreutils-installed-md5.expected <<'MD5_EXPECTED'
  d41d8cd98f00b204e9800998ecf8427e  coreutils-md5-empty.input
  900150983cd24fb0d6963f7d28e17f72  coreutils-md5-abc.input
  MD5_EXPECTED
    cmp coreutils-installed-md5.stdout coreutils-installed-md5.expected

    cp coreutils-build.stdout coreutils-build.stderr \
      coreutils-smoke.stdout coreutils-smoke.stderr \
      coreutils-install.stdout coreutils-install.stderr \
      coreutils-installed-smoke.stdout coreutils-installed-smoke.stderr \
      coreutils-installed-md5.stdout coreutils-installed-md5.expected \
      $out/share/darwin-bootstrap/
''
