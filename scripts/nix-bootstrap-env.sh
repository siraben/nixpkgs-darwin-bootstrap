# shellcheck shell=sh
# Sourced by the Nixpkgs-backed build and timing scripts, before timing.
# Keep these permissions local to this invocation. The independent graphs
# in nix-stage0.sh have smaller, separate allowlists.
bootstrap_files=$(nix eval --raw --file "$ROOT/nix/scripts/darwin/orchestration-host-deps.nix" \
    --apply 'builtins.concatStringsSep " "')
# Each raw stage requests just its own subset of these Apple tools.
stage0_files=$(nix eval --raw --file "$ROOT/nix/stage0/host-tools.nix" \
    --apply 'h: builtins.concatStringsSep " " (builtins.concatLists (builtins.attrValues h))')
NIX_CONFIG="${NIX_CONFIG:-}
builders =
sandbox-fallback = false
extra-allowed-impure-host-deps = $bootstrap_files $stage0_files"
if [ "$(/usr/sbin/sysctl -in hw.optional.arm64)" = 1 ]; then
    # Rosetta must be installed. Include both locations for the dyld cache.
    NIX_CONFIG="$NIX_CONFIG
extra-extra-platforms = x86_64-darwin
extra-sandbox-paths = /Library/Apple/usr/libexec/oah /usr/libexec/rosetta /private/var/db/oah /System/Volumes/Preboot/Cryptexes/OS/System/Library/dyld /System/Cryptexes/OS/System/Library/dyld"
fi
export NIX_CONFIG
