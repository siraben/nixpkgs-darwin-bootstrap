#!/bin/sh
# Exercise the installed tools once signing has finished. This keeps the
# repeated launches for malformed input off Darwin's unsigned code path.
set -eu
mkdir -p "$TARGET/work/check-tools"
cd "$TARGET/work/check-tools"

check() (
    mkdir -p "$1"
    cd "$1"
    /bin/sh "$ROOT/scripts/check-$1.sh" "$TARGET/bin/${2:-$1}"
)

check cc-arch cc_arch-darwin
check kaem
check boot-patch
check m1-split
