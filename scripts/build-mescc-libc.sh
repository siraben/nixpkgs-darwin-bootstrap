#!/bin/sh
# Mes defines three overlapping source lists. Compile the small libraries
# in one interpreter, reuse their objects in libc, then extend libc for TCC.
set -eu
# shellcheck source=scripts/mescc-environment.sh
. "$ROOT/scripts/mescc-environment.sh"
variant=$1
case "$variant" in libc-mini | libc | libc-tcc) ;; *) exit 2 ;; esac
work="$TARGET/work/$variant"
dest="$TARGET/share/$variant"
rm -rf "$work"
mkdir -p "$work/m1" "$work/logs" "$dest"
cd "$work"

# Mes lists the Unix sources under Linux. Use that list for its order
# only. Every kernel-specific entry must have a Darwin implementation.
cat > config.sh << 'CONFIG'
mes_cpu=x86_64
mes_kernel=linux
compiler=mescc
mes_libc=mes
CONFIG
# shellcheck source=/dev/null
. "$MES_PREFIX/build-aux/configure-lib.sh"

# MesCC derives string labels from the output path. Give the same source
# the same name in every batch, including the two different write.c files.
select_source() {
    case "$1" in
        lib/linux/*) mapped=lib/darwin/${1#lib/linux/} ;;
        *) mapped=$1 ;;
    esac
    if [ ! -f "$MES_PREFIX/$mapped" ]; then
        echo "missing Mes source for $1: $mapped" >&2
        exit 1
    fi
    object="m1/$(printf %s "${mapped%.c}" | tr / -).M1"
}

# The order in the list determines the order in both link sections.
# An existing library, if supplied, precedes the new objects.
merge_objects() {
    merge_list=$1
    shift
    while IFS= read -r entry; do
        set -- "$@" "$entry"
    done < "$merge_list"
    "$M1_SPLIT" --merge "$@"
}

# Upstream lists contain whitespace-separated file names.
set -f
if [ "$variant" = libc-mini ]; then
    # Both libraries need globals.c. Keep each library's own link order.
    queued=
    set --
    for library in libc-mini libmescc; do
        case "$library" in
            libc-mini) inputs=${libc_mini_SOURCES:?} ;;
            libmescc) inputs=${libmescc_SOURCES:?} ;;
        esac
        for source in $inputs; do
            select_source "$source"
            echo "$object" >> "logs/$library.list"
            case " $queued " in *" $object "*) continue ;; esac
            queued="$queued $object"
            set -- "$@" "$MES_PREFIX/$mapped" "$object"
        done
    done
    /bin/sh "$MESCC_OBJECTS" "$@" \
        "$SOURCES/mescc-libc-fixtures/libc-mini-puts-smoke.c" puts-smoke.M1
    for library in libc-mini libmescc; do
        mkdir -p "$TARGET/share/$library"
        merge_objects "logs/$library.list" > "$TARGET/share/$library/$library.M1"
    done
    grep -q '^:__raise$' "$TARGET/share/libmescc/libmescc.M1"
    grep -q '^:__sys_call_internal$' "$TARGET/share/libmescc/libmescc.M1"
    cp puts-smoke.M1 "$dest/"
    exit 0
fi

base=
case "$variant" in
    libc)
        # shellcheck disable=SC2086
        set -- ${libc_SOURCES:?}
        archive=libc.M1
        symbols='write _open3'
        ;;
    libc-tcc)
        base="$TARGET/share/libc"
        test -s "$base/libc.M1"
        # shellcheck disable=SC2086
        set -- ${libc_tcc_SOURCES:?}
        for source in ${libc_SOURCES:?}; do
            if [ "${1:-}" != "$source" ]; then
                echo "Mes libc+tcc no longer starts with libc at $source" >&2
                exit 1
            fi
            shift
        done
        archive=libc+tcc.M1
        symbols='fprintf setjmp'
        ;;
esac

# Keep one list per worker. Interleave large and small files, but merge
# objects in source order independently of the worker count.
count=0
for source; do
    select_source "$source"
    printf '%s -> %s\n' "$source" "$mapped" >> logs/sources.map
    printf '%s\n' "$object" >> logs/objects.list
    if [ "$variant" = libc ] && [ -s "$TARGET/work/libc-mini/$object" ]; then
        cp "$TARGET/work/libc-mini/$object" "$object"
        continue
    fi
    printf '%s %s\n' "$mapped" "$object" >> "logs/worker-$((count % mescc_jobs))"
    count=$((count + 1))
done

# Mes allocates input ports from a fixed descriptor table. Bound the
# number of files per interpreter even for the single-worker build.
files_per_batch=20
compile_list() {
    list=$1
    set --
    while read -r source object; do
        set -- "$@" "$MES_PREFIX/$source" "$object"
        if [ "$#" -eq $((2 * files_per_batch)) ]; then
            /bin/sh "$MESCC_OBJECTS" "$@"
            set --
        fi
    done < "$list"
    if [ "$#" -gt 0 ]; then /bin/sh "$MESCC_OBJECTS" "$@"; fi
}

set +f
mescc_parallel compile_list logs/worker-*

set --
if [ -n "$base" ]; then set -- "$base/libc.M1"; fi
merge_objects logs/objects.list "$@" > "$archive"
for symbol in $symbols __sys_call4 ELF_data; do
    grep -q "^:$symbol" "$archive"
done
cp "$archive" "$dest/"
for log in sources.map objects.list; do
    if [ -n "$base" ]; then
        cat "$base/$log" "logs/$log" > "$dest/$log"
    else
        cp "logs/$log" "$dest/"
    fi
done
