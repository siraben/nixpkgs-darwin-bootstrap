#!/bin/sh
# Load the Scheme compiler once. Give each input its own output name,
# since MesCC uses that name to form string labels.
set -eu
export srcdest="$MES_PREFIX/" includedir="$MES_PREFIX/include" libdir="$MES_PREFIX/lib"
export MES_STACK=60000 MES_ARENA=60000000

if [ "$#" -eq 0 ] || [ $(($# % 2)) -ne 0 ]; then
    echo "usage: $0 source.c object.M1 [source.c object.M1 ...]" >&2
    exit 2
fi
if ! "$MES" --no-auto-compile -e mescc-batch "$MESCC" -- "$@" >"$2.stdout" 2>"$2.stderr"; then
    cat "$2.stderr" >&2
    exit 1
fi

# MesCC can leave a solitary '<' in its assembly. Strip it only after
# the compiler has finished writing the named file.
while [ "$#" -gt 0 ]; do
    "$M1_SPLIT" --clean-mescc <"$2" >"$2.clean"
    test -s "$2.clean"
    mv "$2.clean" "$2"
    chmod 444 "$2"
    shift 2
done
