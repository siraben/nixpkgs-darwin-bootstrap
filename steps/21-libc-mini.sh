#!/bin/sh
# Compile a minimal Mes libc, regroup the M1 sections and link the puts
# fixture. Step 14c supplies the splitter before the first MesCC object.
# The smoke binary must print "libc-mini".
set -eu

mes_source="$TARGET/mes-source"
nyacc_dir="$TARGET/nyacc/share/nyacc-1.09.1"
work="$TARGET/work/libc-mini"
rm -rf "$work"
mkdir -p "$work/m1"
cd "$work"

mesLoadPath="$mes_source/module:$mes_source/mes/module:$nyacc_dir/module"

## mescc invocation wrapper; env as in step 20.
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

## Compile one C file to .M1 (-S: compile stage only).  The M2 splitter
## deletes lines consisting of a single '<' from the mescc output;
## the result is made read-only to catch accidental rewrites.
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

## Compile 10 libc source files
compile_m1 "$mes_source/lib/mes/__init_io.c" m1/__init_io.M1
compile_m1 "$mes_source/lib/mes/eputs.c" m1/eputs.M1
compile_m1 "$mes_source/lib/mes/oputs.c" m1/oputs.M1
compile_m1 "$mes_source/lib/mes/globals.c" m1/globals.M1
compile_m1 "$mes_source/lib/stdlib/exit.c" m1/exit.M1
compile_m1 "$mes_source/lib/darwin/x86_64-mes-mescc/_exit.c" m1/_exit.M1
compile_m1 "$mes_source/lib/darwin/x86_64-mes-mescc/_write.c" m1/_write.M1
compile_m1 "$mes_source/lib/stdlib/puts.c" m1/puts.M1
compile_m1 "$mes_source/lib/string/strlen.c" m1/strlen.M1
compile_m1 "$mes_source/lib/mes/write.c" m1/write.M1

cp "$SOURCES/mescc-libc-fixtures/libc-mini-puts-smoke.c" puts-smoke.c
compile_m1 puts-smoke.c puts-smoke.M1

## Split each .M1 into code/data sections and concatenate into a single
## libc-mini.M1 archive.  hex2 lays the image out as code up to the
## :ELF_data label, then data; each mescc .M1 carries its own
## code→data transition, so concatenating whole files would scatter
## data labels through the code region.  The split passes gather every
## file's code first and its data second, and the archive gets one
## shared :ELF_data/:HEX2_data boundary.  Two special cases:
## globals.M1 is all data; exit.M1's data starts at its
## :__call_at_exit global (that label line is kept in the data half).
: > libc-mini.code.M1
: > libc-mini.data.M1
for file in m1/*.M1; do
    if [ "$(basename "$file")" = "globals.M1" ]; then
        cat "$file" >> libc-mini.data.M1
        continue
    fi
    split_label=:ELF_data
    if [ "${file##*/}" = exit.M1 ]; then split_label=:__call_at_exit; fi
    "$TARGET/bin/m1-split" --code --split-label "$split_label" < "$file" >> libc-mini.code.M1
    "$TARGET/bin/m1-split" --data --split-label "$split_label" < "$file" >> libc-mini.data.M1
done
{
    cat libc-mini.code.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    cat libc-mini.data.M1
} > libc-mini.M1

## Build puts-smoke combined image for verification: same split for
## the fixture object, then libc code + fixture code, one boundary,
## libc data + fixture data.
"$TARGET/bin/m1-split" --code < puts-smoke.M1 > puts-smoke.code.M1
"$TARGET/bin/m1-split" --data < puts-smoke.M1 > puts-smoke.data.M1
{
    cat libc-mini.code.M1
    cat puts-smoke.code.M1
    echo ':ELF_data'
    echo ':HEX2_data'
    cat libc-mini.data.M1
    cat puts-smoke.data.M1
} > puts-smoke-combined.M1

## Link recipe as in step 18, with the mescc crt1-libc (calls
## __init_io/main/exit) in place of the mes-m2 crt1.
M1 \
  --architecture amd64 \
  --little-endian \
  -f "$mes_source/lib/m2/x86_64/x86_64_defs.M1" \
  -f "$mes_source/lib/x86_64-mes/x86_64.M1" \
  -f "$mes_source/lib/darwin/x86_64-mes-mescc/crt1-libc.M1" \
  -f puts-smoke-combined.M1 \
  -o puts-smoke.hex2

## --base-address 0x1000000 as for the mes image (step 18).
hex2 \
  --architecture amd64 \
  --little-endian \
  --base-address 0x1000000 \
  -f "$SOURCES/stage0-posix/M2libc/amd64/MACHO-amd64-lowdata.hex2" \
  -f puts-smoke.hex2 \
  -o puts-smoke

macho-patcher m2-segments puts-smoke.hex2 puts-smoke

## Pad to the 0x2800000 __LINKEDIT file offset (see step 05).
dd if=/dev/zero of=puts-smoke bs=1 count=1 seek=41943039 conv=notrunc 2>/dev/null || true
chmod +x puts-smoke

## Smoke test: run the linked binary; stdout must be exactly the
## string the fixture puts().
./puts-smoke > puts-smoke.stdout 2> puts-smoke.stderr
test "$(cat puts-smoke.stdout)" = "libc-mini"

## Stage libc-mini.M1 for downstream phases.
install -d "$TARGET/share/libc-mini"
cp libc-mini.M1 puts-smoke.M1 "$TARGET/share/libc-mini/"
