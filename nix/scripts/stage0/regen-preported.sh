#!/bin/sh
# Recreate the committed Darwin ports outside the bootstrap. Read a
# particular commit, even when the supplied checkout has local edits.
set -eu
export LC_ALL=C
revision=15535f88e25825f01a0de275b6d45f77e618bd6b
upstream=${1:?provide a stage0-posix-amd64 checkout}
m0=${2:?provide the path to M0-darwin}
tools=$(dirname "$0")
dest=${3:-"$tools/../../M2libc/amd64"}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$dest"

for file in catm_AMD64.hex2 M0_AMD64.hex2 cc_amd64.M1; do
    git -C "$upstream" show "$revision:$file" > "$tmp/$file"
done

awk -f "$tools/port-catm-darwin.awk" "$tmp/catm_AMD64.hex2" \
    > "$tmp/catm_AMD64_darwin_body.hex2"
awk -f "$tools/port-m0-darwin.awk" "$tmp/M0_AMD64.hex2" \
    > "$tmp/M0_AMD64_darwin_body.hex2"

"$m0" "$tmp/cc_amd64.M1" "$tmp/cc_amd64.hex2"
awk -f "$tools/port-cc-arch-darwin.awk" "$tmp/cc_amd64.hex2" \
    > "$tmp/cc_arch-0-darwin.hex2"

for file in catm_AMD64_darwin_body.hex2 M0_AMD64_darwin_body.hex2 cc_arch-0-darwin.hex2; do
    test -s "$tmp/$file"
    install -m 644 "$tmp/$file" "$dest/$file"
done
