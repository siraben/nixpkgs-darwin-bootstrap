#!/bin/sh
# Build the independent graph on this machine. These settings apply only to
# this Nix invocation. No flake, existing stdenv or Nixpkgs checkout is needed.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
platform_tools=$(nix eval --raw --file "$root/nix/stage0/host-tools.nix" \
    --apply 'h: builtins.concatStringsSep " " (builtins.concatLists (builtins.attrValues h))')
sandbox_paths='/System/Library/Frameworks /System/Library/PrivateFrameworks /bin/sh /usr/lib'
if [ "$(/usr/bin/uname -m)" = arm64 ]; then
    # The Intel stages run through Apple's translator on this host.
    sandbox_paths="$sandbox_paths /Library/Apple/usr/libexec/oah /usr/libexec/rosetta /private/var/db/oah /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld /System/Cryptexes/OS/System/Library/dyld"
fi
if [ "$#" = 0 ]; then set -- tinycc; fi
exec nix build --file "$root/nix/stage0" --print-out-paths \
    --option sandbox true --option sandbox-fallback false \
    --option builders "" --option substitute false \
    --option allow-import-from-derivation false \
    --option allowed-impure-host-deps "$platform_tools" \
    --option sandbox-paths "$sandbox_paths" "$@"
