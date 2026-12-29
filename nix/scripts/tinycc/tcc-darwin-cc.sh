#!/bin/bash
# Bash 3 treats empty arrays as unbound under nounset.
set -eo pipefail
export LC_ALL=C
unset CPATH C_INCLUDE_PATH LIBRARY_PATH
self=${BASH_SOURCE[0]}
while [ -L "$self" ]; do
    link=$(readlink "$self")
    case "$link" in
        /*) self=$link ;;
        *) self="$(dirname "$self")/$link" ;;
    esac
done
prefix=$(cd -P "$(dirname "$self")/.." && pwd)
tools=$prefix/libexec
share=$prefix/share/darwin-bootstrap
include=$prefix/include/tcc-darwin-bootstrap

out=a.out
explicit_output=0
compile_only=0
preprocess_only=0
args=(-nostdinc)
inputs=()
objects=()
archives=()
library_dirs=()
libraries=()

while (($#)); do
    case "$1" in
        --version | -version | -V | -qversion)
            echo "tcc-darwin-cc bootstrap wrapper"
            case "$1" in
                -V | -qversion) exit 1 ;;
                *) exit 0 ;;
            esac
            ;;
        -c)
            compile_only=1
            args+=("$1")
            shift
            ;;
        -E)
            preprocess_only=1
            args+=("$1")
            shift
            ;;
        -o)
            out="$2"
            explicit_output=1
            shift 2
            ;;
        -o*)
            out="${1#-o}"
            explicit_output=1
            shift
            ;;
        # With -nostdinc all search directories are explicit. Let TinyCC
        # record the headers it reads, including nested and computed includes.
        -MD | -MMD)
            args+=(-MD)
            shift
            ;;
        -MF | -MT | -MQ)
            args+=("$1" "$2")
            shift 2
            ;;
        -MF* | -MT* | -MQ*)
            args+=("$1")
            shift
            ;;
        -Wp,-MD,* | -Wp,-MMD,*)
            args+=(-MD -MF "${1#-Wp,*D,}")
            shift
            ;;
        -I)
            args+=("-I$2")
            shift 2
            ;;
        -I*)
            args+=("$1")
            shift
            ;;
        *.c)
            inputs+=("$1")
            shift
            ;;
        *.o)
            objects+=("$1")
            shift
            ;;
        *.a)
            case "$1" in
                /*) archives+=("$1") ;;
                *) archives+=("$(pwd)/$1") ;;
            esac
            shift
            ;;
        -L)
            library_dirs+=("$2")
            shift 2
            ;;
        -L*)
            library_dirs+=("${1#-L}")
            shift
            ;;
        -l*)
            libraries+=("${1#-l}")
            shift
            ;;
        *)
            args+=("$1")
            shift
            ;;
    esac
done

resolve_libraries() {
    local lib dir path found
    for lib in "${libraries[@]}"; do
        if [ "$lib" = m ]; then
            continue
        fi
        found=0
        for dir in "${library_dirs[@]}" .; do
            path="$dir/lib$lib.a"
            if [ -f "$path" ]; then
                case "$path" in
                    /*) archives+=("$path") ;;
                    *) archives+=("$(cd "$(dirname "$path")" && pwd)/$(basename "$path")") ;;
                esac
                found=1
                break
            fi
        done
        if [ "$found" = 0 ]; then
            case "$lib" in
                c | m | dl) ;;
                *)
                    echo "tcc-darwin-cc: missing library -l$lib" >&2; exit 1
                    ;;
            esac
        fi
    done
}

# The cache is private to the current build. cksum only locates an entry.
# Check its bytes before reuse. Busy, stale or mismatched entries cause
# a private rebuild without waiting for the other job.
prepare_archive() {
    local archive="$1" index="$2" cache="$tmp/archive-$2" entry key
    local name count=0
    if [ -n "${TCC_DARWIN_CACHE_DIR:-}" ]; then
        mkdir -p "$TCC_DARWIN_CACHE_DIR"
        key=$(cksum < "$archive")
        entry="$TCC_DARWIN_CACHE_DIR/tcc-v4-${key// /-}"
        if [ -f "$entry/complete" ] && cmp -s "$archive" "$entry/archive.a"; then
            cache=$entry
        elif mkdir "$entry" 2> /dev/null; then
            cache=$entry
        fi
    fi
    if [ ! -f "$cache/complete" ]; then
        mkdir -p "$cache/extract"
        cache=$(cd "$cache" && pwd)
        cp "$archive" "$cache/archive.a"
        "$tools/boot-ar" t "$cache/archive.a" > "$cache/members"
        (cd "$cache/extract" && "$tools/boot-ar" x ../archive.a)
        while IFS= read -r name; do
            case "$name" in *.o) ;; *) continue ;; esac
            "$tools/elf64-to-m1" --symbols "$cache/extract/$name" > "$cache/$count.tsv"
            count=$((count + 1))
        done < "$cache/members"
        : > "$cache/complete"
    fi
    count=0
    while IFS= read -r name; do
        case "$name" in *.o) ;; *) continue ;; esac
        printf 'M\t%s\n' "$cache/$count.tsv" >> "$tmp/manifest"
        member_files+=("$cache/extract/$name")
        member_prefixes+=("archive_${index}_${count}_")
        member_stems+=("$cache/$index-$count")
        count=$((count + 1))
    done < "$cache/members"
}

split_object() {
    local object="$1" prefix="$2" stem="$3"
    # Publish complete files only. Concurrent jobs may compute the same
    # member, but none can consume partially written M1.
    if [ ! -f "$stem.code" ] || [ ! -f "$stem.data" ]; then
        "$tools/elf64-to-m1" --prefix "$prefix" --split "$object" \
            "$stem.code.$$" "$stem.data.$$"
        mv "$stem.code.$$" "$stem.code"
        mv "$stem.data.$$" "$stem.data"
    fi
    code_files+=("$stem.code")
    data_files+=("$stem.data")
}

select_archives() {
    local index=0 object archive chosen
    [ "${#archives[@]}" -gt 0 ] || return 0
    member_files=()
    member_prefixes=()
    member_stems=()
    printf 'O\t%s\n' "$share/runtime.tsv" > "$tmp/manifest"
    for object in "${objects[@]}"; do
        "$tools/elf64-to-m1" --symbols "$object" > "$tmp/obj-$index.tsv"
        printf 'O\t%s\n' "$tmp/obj-$index.tsv" >> "$tmp/manifest"
        index=$((index + 1))
    done
    index=0
    for archive in "${archives[@]}"; do
        prepare_archive "$archive" "$index"
        index=$((index + 1))
    done
    "$tools/select-members" < "$tmp/manifest" > "$tmp/selected"
    while IFS= read -r chosen; do
        split_object "${member_files[chosen]}" "${member_prefixes[chosen]}" "${member_stems[chosen]}"
    done < "$tmp/selected"
}

# TinyCC resolves quoted headers from the source directory. Pass it the
# original file so the caller's directory stays free of header symlinks.
if ((compile_only || preprocess_only)); then
    if ((explicit_output)); then
        args+=("-o" "$out")
    elif ((compile_only && ! preprocess_only && ${#inputs[@]} == 1)); then
        source_base="${inputs[0]##*/}"
        out="${source_base%.c}.o"
        args+=("-o" "$out")
    fi
    exec "$tools/tcc-boot3" "${args[@]}" -I"$include" "${inputs[@]}" "${objects[@]}"
fi

if ((${#inputs[@]} == 0 && ${#objects[@]} == 0 && ${#archives[@]} == 0)); then
    echo "tcc-darwin-cc: no input files" >&2
    exit 1
fi

tmp=$(mktemp -d)
if [ -n "${TCC_DARWIN_KEEP:-}" ]; then
    echo "tcc-darwin-cc: keeping $tmp" >&2
else
    trap 'rm -rf "$tmp"' EXIT
fi
index=0
for input in "${inputs[@]}"; do
    object="$tmp/source-$index.o"
    "$tools/tcc-boot3" -c "${args[@]}" -I"$include" "$input" -o "$object"
    objects+=("$object")
    index=$((index + 1))
done
resolve_libraries

code_files=()
data_files=()
select_archives
index=0
for object in "${objects[@]}"; do
    split_object "$object" "obj_${index}_" "$tmp/object-$index"
    index=$((index + 1))
done

{
    cat "$share/crt1-tcc-sysv.M1" "$share/syscalls.M1"
    if ((${#code_files[@]})); then cat "${code_files[@]}"; fi
    "$tools/m1-split" --code < "$share/tinycc-sysv-libc.M1"
    printf ':ELF_data\n:HEX2_data\n'
    if ((${#data_files[@]})); then cat "${data_files[@]}"; fi
    "$tools/m1-split" --data < "$share/tinycc-sysv-libc.M1"
    echo ':__boot_init_start'
    "$tools/ctor-table" "${code_files[@]}"
    echo ':__boot_init_end'
} > "$tmp/combined.M1"
if ! "$tools/m1-to-hex2" "$tmp/combined.M1" > "$tmp/combined.hex2" 2> "$tmp/layout"; then
    cat "$tmp/layout" >&2
    exit 1
fi
size=$("$tools/macho-layout" "$share/MACHO-amd64-lowdata.hex2" \
    "$tmp/macho.hex2" < "$tmp/layout")
"$tools/hex2" --architecture amd64 --little-endian --base-address 0x600000 \
    -f "$tmp/macho.hex2" -f "$tmp/combined.hex2" -o "$tmp/program"
sh "$tools/pad-macho.sh" "$tmp/program" "$size"
chmod +x "$tmp/program"
# Keep the basename for signatures and publish only after a successful link.
mkdir "$tmp/signed"
mv "$tmp/program" "$tmp/signed/${out##*/}"
"$tools/sign" "$tmp/signed/${out##*/}"
mv -f "$tmp/signed/${out##*/}" "$out"
