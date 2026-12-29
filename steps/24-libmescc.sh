#!/bin/sh
# Exercise the small MesCC runtime (globals and syscall-internal). The
# combined M1 must define __raise and __sys_call_internal.
set -eu

mes_source="$TARGET/mes-source"
nyacc_dir="$TARGET/nyacc/share/nyacc-1.09.1"
work="$TARGET/work/libmescc"
rm -rf "$work"
mkdir -p "$work/m1"
cd "$work"

mesLoadPath="$mes_source/module:$mes_source/mes/module:$nyacc_dir/module"

mescc() {
    MES_PREFIX="$mes_source" \
      GUILE_LOAD_PATH="$mesLoadPath" \
      srcdest="$mes_source/" \
      includedir="$mes_source/include" \
      libdir="$mes_source/lib" \
      M1="$TARGET/bin/M1" \
      HEX2="$TARGET/bin/hex2" \
      MES_STACK=6000000 \
      MES_ARENA=60000000 \
      MES_MAX_ARENA=60000000 \
      mes-m2 --no-auto-compile -e main \
        "$TARGET/share/mescc-trivial/mescc.scm" -- "$@"
}

compile_m1() {
    source_path="$1"
    output_path="$2"
    mescc -S -I "$mes_source/include" -D HAVE_CONFIG_H=1 \
        "$source_path" -o "$output_path" \
        > "$output_path.stdout" 2> "$output_path.stderr"
    test -s "$output_path"
    "$TARGET/bin/m1-split" --clean-mescc < "$output_path" > "$output_path.clean"
    test -s "$output_path.clean"
    mv "$output_path.clean" "$output_path"
    chmod 444 "$output_path"
}

compile_m1 "$mes_source/lib/mes/globals.c" m1/globals.M1
compile_m1 "$mes_source/lib/darwin/x86_64-mes-mescc/syscall-internal.c" m1/syscall-internal.M1

## Merge into one M1 with a single :ELF_data/:HEX2_data boundary:
## syscall-internal's code, the markers, then globals.M1 verbatim and
## syscall-internal's data.  mescc emits per-file section markers; a
## combined link needs exactly one code→data transition.
{
    "$TARGET/bin/m1-split" --code < m1/syscall-internal.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    cat m1/globals.M1
    "$TARGET/bin/m1-split" --data < m1/syscall-internal.M1
} > libmescc.M1

grep -q '^:__raise' libmescc.M1
grep -q '^:__sys_call_internal' libmescc.M1

install -d "$TARGET/share/libmescc"
cp libmescc.M1 "$TARGET/share/libmescc/"
