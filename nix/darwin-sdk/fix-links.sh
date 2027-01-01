# shellcheck shell=bash
# Check and relativize the SDK's 5,000 links in one pass. Most are
# simple framework links such as Versions/Current -> A.
find "${out:?}" -type l -printf '%p\0%l\0' > "$TMPDIR/sdk-links"
while IFS= read -r -d '' link; do
    IFS= read -r -d '' target
    if [[ $target == "$out"/* ]]; then
        ln -snrf "$target" "$link"
    elif [[ $target != /* ]]; then
        target=${link%/*}/$target
    fi
    # Only a parent directory can take a relative link out of the store.
    if [[ $target/ == */../* ]]; then
        target=$(realpath --no-symlinks --canonicalize-missing "$target")
    fi
    # Check both the immediate target and the full chain. Framework
    # headers often go through a second link named Versions/Current.
    if [[ $target != "${NIX_STORE:?}"/* || ! -e $target || ! -e $link ]]; then
        echo "Invalid SDK link: $link -> $target" >&2
        exit 1
    fi
done < "$TMPDIR/sdk-links"
