#!/bin/sh
# MesCC reparses tcc.h for each input. Group related files so that
# four interpreters can share the work without ten header parses.
set -eu
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
tinycc_src="$TARGET/tinycc-mes-src"

# Keep one copy of the inline functions in tcc.h. The other three
# translation units need only their declarations.
unit() {
    name=$1
    shift
    {
        if [ "$name" != front ]; then
            echo '#define TCC_MES_EXTERN_INLINE 1'
        fi
        printf '#include "%s.c"\n' "$@"
    } > "$name.c"
}

unit front tccpp libtcc tcc
unit gen tccgen
unit elf tccelf tccrun x86_64-link
unit asm x86_64-gen i386-asm tccasm

compile() {
    if ! "$MES" --no-auto-compile -e main "$MESCC" -- -S -o "$1.M1" \
        -I "$tinycc_src" \
        -I "$tinycc_src/include" \
        -I "$MES_PREFIX/include" \
        -D BOOTSTRAP=1 \
        -D HAVE_LONG_LONG=1 \
        -D HAVE_SETJMP=1 \
        -D TCC_TARGET_X86_64=1 \
        -D inline= \
        -D CONFIG_TCCDIR="\"\"" \
        -D CONFIG_SYSROOT="\"\"" \
        -D CONFIG_TCC_CRTPREFIX="\"{B}\"" \
        -D CONFIG_TCC_ELFINTERP="\"/mes/loader\"" \
        -D CONFIG_TCC_LIBPATHS="\"{B}\"" \
        -D CONFIG_TCC_SYSINCLUDEPATHS="\"\"" \
        -D TCC_LIBGCC="\"libc.a\"" \
        -D TCC_LIBTCC1="\"libtcc1.a\"" \
        -D CONFIG_TCC_LIBTCC1_MES=0 \
        -D CONFIG_TCCBOOT=1 \
        -D CONFIG_TCC_STATIC=1 \
        -D CONFIG_USE_LIBGCC=1 \
        -D TCC_MES_LIBC=1 \
        -D TCC_VERSION="\"0.9.28-darwin-bootstrap\"" \
        "$1.c" > "$1.stdout" 2> "$1.stderr"; then
        cat "$1.stderr" >&2
        exit 1
    fi
    test -s "$1.M1"
}

mescc_parallel compile front gen asm elf
"$M1_SPLIT" --merge front.M1 gen.M1 elf.M1 asm.M1 > tcc.M1
grep -q '^:main$' tcc.M1
