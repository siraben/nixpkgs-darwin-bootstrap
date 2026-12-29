#!/bin/sh
# Use identical headers, target settings and runtime code for each compiler.
# The first generation also passes through the inspection steps 30–34.
set -eu
generation=$1
case "$generation" in
    self)
        previous=tcc
        object=tcc.o
        ;;
    boot1)
        previous=tcc-self
        object=tcc-boot1.o
        ;;
    boot2)
        previous=tcc-boot1
        object=tcc-boot2.o
        ;;
    boot3)
        previous=tcc-boot2
        object=tcc-boot3.o
        ;;
    *) exit 2 ;;
esac
case "$2" in object | link) ;; *) exit 2 ;; esac
cc="$TARGET/bin/$previous"
program="tcc-$generation"
work="$TARGET/work/tinycc-$generation-$2"
share="$TARGET/share/tinycc-$generation-object"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

check_elf() {
    test "$(od -An -tx1 -N4 "$1" | tr -d ' \n')" = 7f454c46
}

if [ "$2" = object ]; then
    /bin/sh "$ROOT/scripts/compile-tinycc.sh" "$cc" "$TARGET/mes-source" \
        "$TARGET/tinycc-mes-src" "$object" > "$program.stdout" 2> "$program.stderr"
    check_elf "$object"
    test ! -s "$program.stdout"
    if [ "$generation" = boot3 ]; then
        cmp "$TARGET/share/tinycc-boot2-object/tcc-boot2.o" "$object"
    fi
    mkdir -p "$share"
    cp "$object" "$share/"
    exit 0
fi

cp "$SOURCES/bootstrap-c/tinycc-sysv-libc.c" tinycc-sysv-libc.c
"$cc" -c tinycc-sysv-libc.c -o tinycc-sysv-libc.o \
    > tinycc-sysv-libc.stdout 2> tinycc-sysv-libc.stderr
elf64-to-m1 --prefix tinycc_sysv_libc_ tinycc-sysv-libc.o tinycc-sysv-libc.M1
if [ "$generation" = self ]; then
    unit="$TARGET/share/tinycc-self-m1/tcc-from-elf.M1"
else
    unit="$program.M1"
    elf64-to-m1 --prefix tcc_boot_ "$share/$object" "$unit"
fi
/bin/sh "$ROOT/scripts/link-tinycc-m1.sh" "$program" "$unit" tinycc-sysv-libc.M1
"./$program" -version > version.stdout 2> version.stderr
grep -q '0.9.28-darwin-bootstrap' version.stdout
test ! -s version.stderr
# The first two compilers compile the complete next generation. Compare
# the final pair on a small, independent input as well.
case "$generation" in
    boot2 | boot3)
        cp "$SOURCES/tinycc-fixtures/hello.c" .
        "./$program" -c hello.c -o hello.o
        check_elf hello.o
        ;;
esac

if [ "$generation" = boot3 ]; then
    # TinyCC uses setjmp for error recovery. A syntax error must produce
    # an ordinary diagnostic, even after the switch from the Mes runtime.
    printf '#error bootstrap-diagnostic\n' > reject.c
    status=0
    "./$program" -c reject.c -o reject.o 2> reject.log || status=$?
    test "$status" = 1
    grep -q bootstrap-diagnostic reject.log
    test ! -e reject.o

    # The driver signs installed copies with different identifiers. Compare
    # the full unsigned files here while both work directories still exist.
    reference="$TARGET/work/tinycc-boot2-link"
    cmp "$reference/tinycc-sysv-libc.o" tinycc-sysv-libc.o
    cmp "$reference/tcc-boot2" "$program"
    cmp "$reference/hello.o" hello.o
    echo "TinyCC boot2 and boot3 match (compiler, runtime and test object)"
fi
install "$program" "$TARGET/bin/$program"
