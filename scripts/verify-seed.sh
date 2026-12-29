#!/bin/sh
# Verify the actual file that will run, including a staged copy.
set -eu
pin=$1
seed=$2
IFS= read -r expected < "$pin"
sum=$(OPENSSL_CONF=/dev/null /usr/bin/openssl dgst -sha256 < "$seed")
if [ "${sum##* }" != "$expected" ]; then
    echo "SHA-256 mismatch for $seed" >&2
    exit 1
fi
