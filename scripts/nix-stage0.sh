#!/bin/sh
# Build the independent graph on this machine. These settings apply only to
# this Nix invocation. No flake, existing stdenv or Nixpkgs checkout is needed.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
graph="$root/nix/stage0"
if [ "${1:-}" = --native ]; then
    shift
    platform_tools=/usr/lib/libSystem.B.dylib
    sandbox_paths=
    seed_system=aarch64-darwin
    if [ "${1:-}" = --from-amd64 ]; then
        shift
        seed_system=x86_64-darwin
        sandbox_paths=$("$root/scripts/nix-rosetta-paths.sh")
    fi
    if [ "$#" = 0 ]; then set -- m2; fi
    set -- --argstr system aarch64-darwin --argstr seedSystem "$seed_system" "$@"
else
    if [ "${1:-}" = --trace ]; then
        shift
        graph="$graph/trace.nix"
        if [ "$#" = 0 ]; then set -- tools; fi
        set -- --print-build-logs "$@"
    fi
    platform_tools=$(nix eval --raw --file "$root/nix/stage0/host-tools.nix" \
        --apply 'h: builtins.concatStringsSep " " (builtins.concatLists (builtins.attrValues h))')
    sandbox_paths='/System/Library/Frameworks /System/Library/PrivateFrameworks /bin/sh /usr/lib'
    sandbox_paths="$sandbox_paths $("$root/scripts/nix-rosetta-paths.sh")"
    if [ "$#" = 0 ]; then set -- make; fi
fi
exec nix build --file "$graph" --print-out-paths \
    --option sandbox true --option sandbox-fallback false \
    --option builders "" --option substitute false \
    --option allow-import-from-derivation false \
    --option allowed-impure-host-deps "$platform_tools" \
    --option sandbox-paths "$sandbox_paths" "$@"
