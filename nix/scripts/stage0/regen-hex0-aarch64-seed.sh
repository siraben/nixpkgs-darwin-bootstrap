#!/bin/sh
# Authoring only. The bootstrap reads the reviewed binary and hex0 listing.
set -eu
mode=${1:---check}
case "$mode" in
    --check | --write) ;;
    *)
        echo "usage: $0 [--check|--write]" >&2; exit 2
        ;;
esac

cd "$(dirname "$0")/../../.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
name=hex0-aarch64-darwin
clang -arch arm64 -c "nix/hex0/$name.S" -o "$tmp/hex0.o"
python3 nix/scripts/stage0/aarch64-seed.py "$tmp/hex0.o" "$tmp"
chmod 755 "$tmp/seed"
codesign --verify --strict "$tmp/seed"
shasum -a 256 "$tmp/seed" | cut -d' ' -f1 > "$tmp/hash"

if [ "$mode" != --write ]; then
    cmp "$tmp/hash" "seed/$name.sha256"
    cmp "$tmp/seed" "seed/$name"
    cmp "$tmp/seed.hex0" "nix/hex0/$name.hex0"
fi
"$tmp/seed" "$tmp/seed.hex0" "$tmp/self"
cmp "$tmp/seed" "$tmp/self"

if [ "$mode" = --write ]; then
    # nix/hex0/seed contains symlinks. Install at their destination.
    install -m755 "$tmp/seed" "seed/$name"
    install -m644 "$tmp/hash" "seed/$name.sha256"
    install -m644 "$tmp/seed.hex0" "nix/hex0/$name.hex0"
fi
echo "$name reproduced itself ($(cat "$tmp/hash"))"
