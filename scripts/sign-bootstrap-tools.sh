#!/bin/sh
# Sign only newly linked Intel images. Publish a fresh inode so Darwin
# never needs to reuse a cached signature for different bytes.
set -eu
[ "${BOOT_SIGN_EXECUTABLES:-1}" = 1 ] || exit 0
signer=${0%/*}/macho-sign
if [ ! -x "$signer" ]; then
    signer="$TARGET/bin/macho-sign"
fi
for tool in "$@"; do
    case "$tool" in
        "${TARGET:-}"/bin/hex0)
            echo "refusing to sign the seed" >&2; exit 1
            ;;
        /nix/store/*)
            # A Nix builder can write only its own new files.
            case "$tool" in
                "${out:?missing Nix output}"/*) ;;
                *)
                    echo "refusing to sign a store input" >&2; exit 1
                    ;;
            esac
            ;;
    esac
    test -f "$tool" && test -x "$tool" && test ! -L "$tool" || {
        echo "expected a new executable at $tool" >&2
        exit 1
    }
    # macho-sign requires a new path and rejects signed or malformed images.
    temporary="$tool.signed.$$"
    "$signer" "$tool" "$temporary"
    mv -f "$temporary" "$tool"
done
