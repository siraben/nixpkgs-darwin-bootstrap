#!/bin/sh
# Include signing in the same timing and failure boundary as the step.
set -eu
step=$1
outputs=$2
signer=$TARGET/bin/macho-sign
had_signer=no
if [ -x "$signer" ]; then had_signer=yes; fi
/bin/sh "$step"
[ "${BOOT_SIGN_EXECUTABLES:-1}" = 1 ] && [ -x "$signer" ] || exit 0

set --
if [ "$had_signer" = no ]; then
    # Sign the signer first, then catch up once on the early tools.
    /bin/sh "$ROOT/scripts/sign-bootstrap-tools.sh" "$signer"
    for file in "$TARGET/bin/"*; do
        case "${file##*/}" in hex0 | macho-sign) continue ;; esac
        set -- "$@" "$file"
    done
else
    # The manifest lists only tools installed outside the signing driver.
    set -f
    for name in $outputs; do
        set -- "$@" "$TARGET/bin/$name"
    done
fi
if [ "$#" -gt 0 ]; then
    /bin/sh "$ROOT/scripts/sign-bootstrap-tools.sh" "$@"
fi
