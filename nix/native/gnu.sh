# shellcheck shell=bash
# Use the release Makefiles. Ask for generated headers before compiling
# individual programs so we can leave the documentation tools for later.
set -eu -o pipefail
: "${triple:?}" "${darwinArch:?}" "${src:?}" "${version:?}" "${tool:?}" "${out:?}" "${NIX_BUILD_CORES:?}"
export SHELL="$BASH" CONFIG_SHELL="$BASH"
mkdir -p source "$out/bin"
cd source
case "$src" in
    *.tar.gz) gzip -dc "$src" ;;
    *.tar.xz) xz -dc "$src" ;;
    *) exit 1 ;;
esac | tar xf -
cd ./*/
for file in ${patches:-}; do
    patch --batch -s -p"${patchLevel:-1}" < "$file"
done

configure() {
    "$BASH" ./configure --prefix="$out" --disable-dependency-tracking \
        --build="$triple" --host="$triple" "$@"
}
build() {
    make -j"$NIX_BUILD_CORES" SHELL="$BASH" "$@"
}

case "$tool" in
    coreutils)
        configure --disable-nls --without-libgmp --without-openssl --without-selinux \
            --enable-install-program=kill,uptime --enable-single-binary=symlinks
        # libstdbuf may finish before ginstall points to a linked binary.
        build INSTALL=install install-exec
        test "$("$out/bin/uname" -m)" = "$darwinArch"
        printf 'a,1\0b,2\0' | "$out/bin/cut" -zd, -f2 > fields
        printf '1\0002\000' | cmp - fields
        ;;
    diffutils)
        PR_PROGRAM="${coreutils:?}/bin/pr" configure --disable-nls
        build -C lib
        build -C src install-exec
        ;;
    findutils)
        # xargs needs an absolute path for its default command.
        : "${coreutils:?}"
        sed -i "/char default_cmd/s|\"echo\"|\"$coreutils/bin/echo\"|" xargs/xargs.c
        SORT="$coreutils/bin/sort" configure --disable-nls --without-selinux
        build -C gl/lib
        build -C lib
        build -C find install-exec
        build -C xargs install-exec
        ;;
    gnumake)
        CXX=c++ configure --disable-nls --without-guile
        build -C lib
        build install-binPROGRAMS
        ;;
    gnused)
        configure --disable-nls --without-selinux --disable-acl
        # The full target would also build manuals and tests.
        printf "\nheaders: \$(BUILT_SOURCES)\n" >> Makefile
        build headers
        build sed/sed
        cp sed/sed "$out/bin/"
        echo before > mode
        chmod 751 mode
        "$out/bin/sed" -i s/before/after/ mode
        test -x mode
        test "$(cat mode)" = after
        ;;
    gnugrep)
        configure --disable-nls --disable-perl-regexp
        build -C lib
        build -C src grep
        cp src/grep "$out/bin/"
        ;;
    gawk)
        configure --disable-nls --without-readline --without-mpfr --disable-extensions
        build -C support
        build gawk
        cp gawk "$out/bin/"
        ln -s gawk "$out/bin/awk"
        ;;
    gnutar)
        configure --disable-nls --disable-acl --without-selinux --without-xattrs
        build -C gnu
        build -C lib
        build -C src tar
        cp src/tar "$out/bin/"
        ;;
    gzip)
        configure
        build -C lib
        build version.h version.c
        build gzip
        cp gzip "$out/bin/"
        ;;
    bzip2)
        build CC="$CC" AR="$AR" RANLIB="$RANLIB" CFLAGS="$CFLAGS -D_FILE_OFFSET_BITS=64" bzip2
        cp bzip2 "$out/bin/"
        ln -s bzip2 "$out/bin/bunzip2"
        ln -s bzip2 "$out/bin/bzcat"
        ;;
    jq)
        printf '#!%s\necho %s\n' "$BASH" "$version" > scripts/version
        options=(--disable-nls --disable-shared --disable-decnum --with-oniguruma=no)
        configure "${options[@]}"
        # config.status also records the temporary compiler and build directory.
        # Keep just the feature choices for jq --build-configuration.
        printf '#define JQ_CONFIG "%s"\n' "${options[*]}" > src/config_opts.inc
        build src/builtin.inc src/version.h
        build jq
        cp jq "$out/bin/"
        test "$("$out/bin/jq" --build-configuration)" = "${options[*]}"
        ;;
    xz)
        configure --disable-nls --disable-shared --disable-scripts --disable-xzdec \
            --disable-lzmadec --disable-lzmainfo --disable-doc --disable-debug --disable-sandbox
        build -C src/liblzma
        build -C src/xz xz
        cp src/xz/xz "$out/bin/"
        ln -s xz "$out/bin/unxz"
        ln -s xz "$out/bin/xzcat"
        ;;
    patch)
        configure
        build -C lib
        build -C src patch
        cp src/patch "$out/bin/"
        ;;
    *) exit 1 ;;
esac
