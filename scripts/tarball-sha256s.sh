#!/bin/sh
# Source this file from an extraction step with ROOT set. Run it directly
# to check the complete local mirror without fetching or writing anything.

boot_check_digest() (
    if [ ! -f "$1" ]; then
        echo "missing $1; run scripts/fetch-sources.sh first" >&2
        exit 1
    fi
    # The mirror can be populated before the seed runs. Extraction always
    # names the verifier built by this chain and must fail if it is missing.
    if [ "$#" -eq 3 ]; then
        sum=$("$3" < "$1") || exit 1
    else
        sum=$(OPENSSL_CONF=/dev/null /usr/bin/openssl dgst -sha256 < "$1") || exit 1
        sum=${sum##* }
    fi
    if [ "$sum" != "$2" ]; then
        echo "$1: SHA256 mismatch (got $sum, expected $2)" >&2
        exit 1
    fi
)

boot_verify_tarball() (
    while read -r hash url || [ -n "$hash$url" ]; do
        if [ "${url##*/}" = "${1##*/}" ]; then
            boot_check_digest "$1" "$hash" "$TARGET/bin/boot-sha256"
            exit $?
        fi
    done < "$ROOT/scripts/tarballs.txt"
    echo "no pinned SHA-256 for ${1##*/}" >&2
    exit 1
)

# The callback receives the absolute cache path, hash and upstream URL.
boot_each_tarball() (
    seen=' '
    while read -r hash url || [ -n "$hash$url" ]; do
        case "$hash" in
            *[!a-f0-9]*)
                echo "invalid SHA-256 for $url" >&2; exit 1
                ;;
        esac
        [ "${#hash}" = 64 ] || {
            echo "invalid SHA-256 for $url" >&2; exit 1
        }
        name=${url##*/}
        case "$name" in
            '' | . | .. | *[!a-zA-Z0-9._+-]*)
                echo "invalid archive name: $name" >&2; exit 1
                ;;
        esac
        case "$seen" in
            *" $name "*)
                echo "duplicate archive: $name" >&2; exit 1
                ;;
        esac
        seen="$seen$name "
        "$1" "$ROOT/tarballs/$name" "$hash" "$url" || exit 1
    done < "$ROOT/scripts/tarballs.txt" || exit 1
    [ "$seen" != ' ' ] || {
        echo "empty archive manifest" >&2; exit 1
    }
)

case "$0" in
    */tarball-sha256s.sh | tarball-sha256s.sh)
        set -eu
        ROOT="$(cd -- "$(dirname -- "$0")/.." && pwd)"
        verify_one() {
            boot_check_digest "$1" "$2" || return 1
            printf '%s  %s\n' "$2" "${1##*/}"
        }
        boot_each_tarball verify_one
        ;;
esac
