#!/bin/sh
# Populate tarballs/ from a local mirror or pinned release URLs. Verify each
# candidate before replacing any existing file, even for a local copy.
set -eu
ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
. "$ROOT/scripts/tarball-sha256s.sh"
. "$ROOT/scripts/cctools.sh"

fetch() (
    target=$1
    name=${target##*/}
    if [ -f "$target" ] && boot_check_digest "$target" "$2"; then
        printf '%s: verified cache\n' "$name"
        exit 0
    fi

    tmp=$(mktemp "$ROOT/tarballs/.$name.XXXXXX") || exit 1
    trap 'rm -f "$tmp"' EXIT
    if [ -n "${BOOT_TARBALL_DIR:-}" ] && [ -f "$BOOT_TARBALL_DIR/$name" ]; then
        cp "$BOOT_TARBALL_DIR/$name" "$tmp" || exit 1
    else
        printf '%s: downloading %s\n' "$name" "$3"
        /usr/bin/curl -fsSL "$3" -o "$tmp" || exit 1
    fi
    boot_check_digest "$tmp" "$2" || exit 1
    mv "$tmp" "$target" || exit 1
    printf '%s: verified %s\n' "$name" "$2"
)

verify() {
    boot_check_digest "$1" "$2" || return 1
    printf '%s  %s\n' "$2" "${1##*/}"
}

case "$*" in
    '')
        mkdir -p "$ROOT/tarballs"
        action=fetch
        ;;
    --verify) action=verify ;;
    *)
        echo "usage: $0 [--verify]" >&2
        exit 2
        ;;
esac

boot_each_tarball "$action"
boot_cctools "$action"
