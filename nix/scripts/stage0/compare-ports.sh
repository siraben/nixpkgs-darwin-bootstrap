#!/bin/sh
# Show the Darwin changes against pristine sources, including when the
# supplied checkout is on another branch. No porting tool runs at build time.
set -eu
revision=15535f88e25825f01a0de275b6d45f77e618bd6b
upstream=${1:?provide a stage0-posix-amd64 checkout}
ports=$(dirname "$0")/../../M2libc/amd64
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

compare() {
    git -C "$upstream" show "$revision:$1" > "$tmp/$1"
    diff -u -L "a/$1" -L "b/$1" "$tmp/$1" "$ports/$2" || test "$?" = 1
}

compare M0_AMD64.hex2 M0_AMD64_darwin_body.hex2
compare cc_amd64.M1 cc_amd64_darwin.M1
