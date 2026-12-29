#!/bin/sh
# Build the independent graph on this machine. These settings apply only to
# this Nix invocation. No flake, existing stdenv or Nixpkgs checkout is needed.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
if [ "${1:-}" = --native ]; then
    shift
    platform_tools=/usr/lib/libSystem.B.dylib
    sandbox_paths=
    seed_system=aarch64-darwin
    if [ "${1:-}" = --from-amd64 ]; then
        shift
        seed_system=x86_64-darwin
    fi
    if [ "$#" = 0 ]; then set -- m2; fi
    set -- --argstr system aarch64-darwin --argstr seedSystem "$seed_system" "$@"
else
    platform_tools=$(nix eval --raw --file "$root/nix/stage0/host-tools.nix" \
        --apply 'h: builtins.concatStringsSep " " (builtins.concatLists (builtins.attrValues h))')
    sandbox_paths='/System/Library/Frameworks /System/Library/PrivateFrameworks /bin/sh /usr/lib'
    if [ "$(/usr/bin/uname -m)" = arm64 ]; then
        # The Intel stages run through Apple's translator on this host.
        sandbox_paths="$sandbox_paths /Library/Apple/usr/libexec/oah /usr/libexec/rosetta /private/var/db/oah /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld /System/Cryptexes/OS/System/Library/dyld"
    fi
    if [ "$#" = 0 ]; then set -- make; fi
fi
exec nix build --file "$root/nix/stage0" --print-out-paths \
    --option sandbox true --option sandbox-fallback false \
    --option builders "" --option substitute false \
    --option allow-import-from-derivation false \
    --option allowed-impure-host-deps "$platform_tools" \
    --option sandbox-paths "$sandbox_paths" "$@"
