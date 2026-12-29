#!/bin/sh
# The Mes port supplies its own M1 definitions and startup code. Link
# the interpreter at the same base as all other lowdata images.
set -eu
mes="$TARGET/mes-source"
mkdir -p "$TARGET/work/mes-m2"
cd "$TARGET/work/mes-m2"

M1 --architecture amd64 --little-endian \
    -f "$mes/lib/m2/x86_64/x86_64_defs.M1" \
    -f "$mes/lib/x86_64-mes/x86_64.M1" \
    -f "$mes/lib/darwin/x86_64-mes-m2/crt1.M1" \
    -f "$TARGET/share/mes-m2-probe/mes.M1" -o mes.hex2
/bin/sh "$ROOT/scripts/link-hex2.sh" hex2 mes.hex2 mes-m2
install -m 755 mes-m2 "$TARGET/bin/mes-m2"

MES_PREFIX="$mes" GUILE_LOAD_PATH="$mes/module:$mes/mes/module" \
    "$TARGET/bin/mes-m2" -c "(display 'Hello,M2-mes!) (newline)" \
    > mes-m2-run.stdout 2> mes-m2-run.stderr || {
        cat mes-m2-run.stderr >&2
        exit 1
    }
grep -qx 'Hello,M2-mes!' mes-m2-run.stdout
test ! -s mes-m2-run.stderr
