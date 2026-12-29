#!/bin/sh
# Mes defines libc+tcc as the regular libc followed by extra sources.
# Compile each translation unit once. Keep Mes's order in both sections
# even when independent compilations finish out of order.
set -eu
variant=$1
cp "$2" config.sh
dest=$3
base=${4:-}
mkdir -p m1 logs "$dest"
# shellcheck source=nix/mescc-libc/fixtures/libc-config.sh
. ./config.sh
# shellcheck source=/dev/null
. "$MES_PREFIX/build-aux/configure-lib.sh"

# These two upstream variables are whitespace-separated source lists.
# Split them into arguments without expanding wildcard characters.
: "${libc_SOURCES:?}" "${libc_tcc_SOURCES:?}"
set -f
case "$variant" in
    libc)
        # shellcheck disable=SC2086
        set -- $libc_SOURCES
        archive=libc.M1
        symbols='write _open3'
        ;;
    libc-tcc)
        test -s "${base:?missing Mes libc}/libc.M1"
        # shellcheck disable=SC2086
        set -- $libc_tcc_SOURCES
        for source in $libc_SOURCES; do
            if [ "${1:-}" != "$source" ]; then
                echo "Mes libc+tcc no longer starts with libc at $source" >&2
                exit 1
            fi
            shift
        done
        archive=libc+tcc.M1
        symbols='fprintf setjmp'
        ;;
    *) exit 2 ;;
esac

export srcdest="$MES_PREFIX/" includedir="$MES_PREFIX/include" libdir="$MES_PREFIX/lib"
export MES_STACK=6000000 MES_ARENA=60000000 MES_MAX_ARENA=60000000

compile() {
    # MesCC uses the output name in string labels. Give it the canonical
    # name and clean its output in a separate file.
    "$MES" --no-auto-compile -e main "$MESCC" -- \
        -S -I "$includedir" -D HAVE_CONFIG_H=1 "$MES_PREFIX/$1" -o "$2" \
        >"$2.stdout" 2>"$2.stderr" || {
            cat "$2.stderr" >&2
            exit 1
        }
    "$M1_SPLIT" --clean-mescc <"$2" >"$2.clean"
    mv "$2.clean" "$2"
    test -s "$2"
    chmod 444 "$2"
}

jobs=${BOOT_MESCC_JOBS:-2}
case "$jobs" in
    '' | 0 | *[!0-9]*)
        echo "invalid MesCC parallelism: $jobs" >&2; exit 2
        ;;
esac
pids=
count=0
wait_for_batch() {
    status=0
    for pid in $pids; do
        wait "$pid" || status=1
    done
    pids=
    count=0
    return "$status"
}

for source; do
    mapped=$source
    case "$source" in
        lib/linux/*) mapped=lib/darwin/${source#lib/linux/} ;;
    esac
    if [ ! -f "$MES_PREFIX/$mapped" ]; then mapped=$source; fi
    object="m1/$(printf %s "${mapped%.c}" | tr / -).M1"
    printf '%s -> %s\n' "$source" "$mapped" >>logs/sources.map
    printf '%s\n' "$object" >>logs/objects.list
    compile "$mapped" "$object" &
    pids="$pids $!"
    count=$((count + 1))
    if [ "$count" -eq "$jobs" ]; then wait_for_batch; fi
done
wait_for_batch

# The globals unit is all data. The exit table starts at a real symbol,
# which must survive the split. Drop the old archive's section markers.
emit_section() {
    if [ -n "$base" ]; then "$M1_SPLIT" "$1" <"$base/libc.M1"; fi
    while IFS= read -r object; do
        case "${object##*/}" in
            lib-mes-globals.M1) if [ "$1" = --data ]; then cat "$object"; fi ;;
            lib-stdlib-exit.M1) "$M1_SPLIT" "$1" --split-label :__call_at_exit <"$object" ;;
            *) "$M1_SPLIT" "$1" --split-label :ELF_data <"$object" ;;
        esac
    done <logs/objects.list
}

{
    emit_section --code
    printf ':ELF_data\n:HEX2_data\n'
    emit_section --data
} >"$archive"
for symbol in $symbols __sys_call4 ELF_data; do
    grep -q "^:$symbol" "$archive"
done
cp "$archive" "$dest/"
for log in sources.map objects.list; do
    if [ -n "$base" ]; then
        cat "$base/$log" "logs/$log" >"$dest/$log"
    else
        cp "logs/$log" "$dest/"
    fi
done
