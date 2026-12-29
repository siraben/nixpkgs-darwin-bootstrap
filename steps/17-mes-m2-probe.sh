#!/bin/sh
# Kaem runs the M2-Planet command in the patched Mes build script.
# Step 18 links the resulting M1 for Mach-O.
set -eu

mes_source="$TARGET/mes-source"
if [ ! -d "$mes_source" ]; then
    echo "missing $mes_source; run 15-mes-source.sh first" >&2
    exit 1
fi

work="$TARGET/work/mes-m2-probe"
rm -rf "$work"
mkdir -p "$work"
cd "$work"

srcdest="$mes_source/" cc_cpu=x86_64 mes_cpu=x86_64 stage0_cpu=amd64 \
    "$TARGET/bin/kaem" -f "$mes_source/kaem.run" > mes-m2.stdout 2> mes-m2.stderr || {
        tail -20 mes-m2.stderr >&2
        exit 1
    }

test -s m2/mes.M1
install -d "$TARGET/share/mes-m2-probe"
cp m2/mes.M1 "$TARGET/share/mes-m2-probe/mes.M1"
