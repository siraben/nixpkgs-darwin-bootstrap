#!/bin/sh
# Rebuild just the last client of a timed run without Apple's shells.
set -eu
run=${1:?expected a timing directory}
system=$(sed -n 's/^system=//p' "$run/hardware.txt")
tag=$(sed -n 's/^seed_tag=//p' "$run/hardware.txt")
case "$system$tag" in
    *[!a-z0-9_-]*)
        echo "Invalid system or seed tag" >&2; exit 1
        ;;
esac
hello=$(awk '$2 == "seed-darwin-hello" && $6 == 0 {print $12}' "$run/stages.tsv")

cd "$(dirname "$0")/.."
plan=$(nix eval --offline --json --no-write-lock-file --option allow-import-from-derivation false \
    .#lib.darwinHelloCheck --apply "test: test \"$system\" \"$tag\"")
if [ ! -x "$hello/bin/hello" ] || [ "$hello" != "$(echo "$plan" | jq -er .original)" ]; then
    echo "Keep the completed Hello build and use the same bootstrap revision" >&2
    exit 1
fi

# A cached result would skip the sandbox probe. Ask Nix to repeat it.
drv=$(echo "$plan" | jq -er .check)
out=$(nix-store --query --outputs "$drv")
set --
if [ -d "$out" ]; then set -- --rebuild; fi
paths=
if [ "$system" = x86_64-darwin ]; then paths=$(scripts/nix-rosetta-paths.sh); fi
scripts/nix-bootstrap.sh --offline --no-link -L "$@" --option substitute false \
    --option sandbox-paths "$paths" --option allowed-impure-host-deps \
    "/usr/lib/libSystem.B.dylib /usr/lib/system/libunc.dylib /dev/zero /dev/random /dev/urandom" \
    "$drv^out"

# Compare the whole installation, including the manual and info pages.
original=$(nix hash path "$hello")
restricted=$(nix hash path "$out")
if [ "$original" != "$restricted" ]; then
    echo "Hello differs between $hello and $out" >&2
    exit 1
fi
/usr/bin/codesign --verify --strict "$out/bin/hello"
echo "Both installations match $original"
