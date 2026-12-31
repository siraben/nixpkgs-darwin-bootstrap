# shellcheck shell=sh
# Read the same release as nix/macho/assembler.nix. Pass it to the
# caller just like an entry from boot_each_tarball.
boot_cctools() (
    while read -r hash format url; do
        case "$url" in
            https://github.com/apple-oss-distributions/cctools/archive/cctools-*.tar.gz)
                [ "$format" = tar ] || break
                "$1" "$ROOT/tarballs/${url##*/}" "$hash" "$url"
                exit $?
                ;;
        esac
    done < "$ROOT/nix/darwin-stdenv/sources.txt"
    echo "missing cctools source" >&2
    exit 1
)
