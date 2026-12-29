#!/bin/sh
# Each recipe names its compiler, assembler and linker. The first versions
# take a single file, so catm joins their inputs in the order M1 and hex2
# will later read them.
m2_begin() {
    tool=$1
    case "$tool" in
        '' | -* | *[!a-zA-Z0-9-]*) exit 2 ;;
    esac
    libc="$SOURCES/stage0-posix/M2libc"
    amd64="$libc/amd64"
    tools="$SOURCES/stage0-posix/mescc-tools"

    mkdir -p "$TARGET/work/$tool"
    cd "$TARGET/work/$tool" || exit 1
}

# Before M1 we only have the core runtime and a single-pass C compiler.
m2_compile_core() {
    M2-darwin --architecture amd64 --bootstrap-mode \
        -f "$amd64/Darwin/bootstrap.c" \
        -f "$libc/bootstrappable.c" \
        "$@" -o "$tool.M1"
}

m2_compile() {
    M2-darwin --architecture amd64 \
        -f "$libc/sys/types.h" \
        -f "$libc/stddef.h" \
        -f "$libc/sys/utsname.h" \
        -f "$amd64/Darwin/unistd.c" \
        -f "$amd64/Darwin/fcntl.c" \
        -f "$amd64/Darwin/sys/stat.c" \
        -f "$libc/fcntl.c" \
        -f "$libc/ctype.c" \
        -f "$libc/stdlib.c" \
        -f "$libc/string.c" \
        -f "$libc/stdarg.h" \
        -f "$libc/stdio.h" \
        -f "$libc/stdio.c" \
        -f "$libc/bootstrappable.c" \
        "$@" -o "$tool.M1"
}

m2_compile_hex2() {
    m2_compile \
        -f "$tools/hex2.h" \
        -f "$tools/hex2_linker.c" \
        -f "$tools/hex2_word.c" \
        -f "$tools/hex2.c"
}

m2_assemble() {
    if [ "$1" = M0-darwin ]; then
        catm-darwin combined.M1 \
            "$amd64/amd64_defs.M1" "$amd64/libc-core-Darwin.M1" "$tool.M1"
        M0-darwin combined.M1 "$tool.hex2"
    else
        "$1" --architecture amd64 --little-endian \
            -f "$amd64/amd64_defs.M1" \
            -f "$amd64/libc-full-Darwin.M1" \
            -f "$tool.M1" -o "$tool.hex2"
    fi

    # A missed macro looks like input to the hex decoder.
    if grep -Eq 'sub_rdi|lea_r9|mov_rdi,rbp|DWORD|DEFINE' "$tool.hex2"; then
        echo "$tool.hex2 contains untranslated M1 tokens" >&2
        exit 1
    fi
}

m2_link() {
    header="$amd64/MACHO-amd64-lowdata.hex2"
    if [ "$1" = hex2-darwin ]; then
        catm-darwin combined.hex2 "$header" "$tool.hex2"
        hex2-darwin combined.hex2 "$tool"
    else
        "$1" --architecture amd64 --little-endian --base-address 0x600000 \
            -f "$header" -f "$tool.hex2" -o "$tool"
    fi

    # The header reserves space through __LINKEDIT at 0x2800000. Find the
    # text/data boundary from labels in the body before extending the file.
    macho-patcher m2-segments "$tool.hex2" "$tool"
    /bin/sh "$ROOT/scripts/pad-macho.sh" "$tool" 41943040
    install -m 755 "$tool" "$TARGET/bin/$tool"
}

# With M1 and hex2 in hand, the remaining recipes differ only in C input.
build_m2_tool() (
    m2_begin "$1"
    shift
    m2_compile "$@"
    m2_assemble M1
    m2_link hex2
)
