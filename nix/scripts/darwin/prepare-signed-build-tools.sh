#!/usr/bin/env bash
# Source sign-copy.sh first.
: "${out:?set the output path}"

# Some cctools executables are multi-call programs: ranlib is libtool with
# a different argv[0]. Namespace copies by directory, never by renaming them.
prepare_signed_cctools() {
    cctools_source="$1"
    signing_tools_source="$2"
    DARWIN_SIGNED_CCTOOLS="$out/cctools"
    DARWIN_SIGNED_SIGNING_TOOLS="$out/signing"
    export DARWIN_SIGNED_CCTOOLS DARWIN_SIGNED_SIGNING_TOOLS
    /bin/mkdir -p "$DARWIN_SIGNED_CCTOOLS" "$DARWIN_SIGNED_SIGNING_TOOLS"

    for cctools_tool_name in ar nm ranlib strip lipo otool codesign_allocate; do
        prepare_signed_build_tool "cctools/$cctools_tool_name" \
            "$cctools_source/bin/$cctools_tool_name"
    done
    export CODESIGN_ALLOCATE="$DARWIN_SIGNED_CCTOOLS/codesign_allocate"
    for signing_tool_name in codesign sigtool; do
        prepare_signed_build_tool "signing/$signing_tool_name" \
            "$signing_tools_source/bin/$signing_tool_name"
    done
}

prepare_signed_path_tool() {
    path_tool_name="$1"
    source_path_tool="$(command -v "$path_tool_name")"
    case "$source_path_tool" in
        /*) ;;
        *)
            echo "signed build-tool preparation did not resolve $path_tool_name to an executable path" >&2
            return 1
            ;;
    esac
    prepare_signed_build_tool "bin/$path_tool_name" "$source_path_tool"
}

# Make is intentionally absent. TinyCC builds it in the next stage.
/bin/mkdir -p "$out/bin"
for path_tool_name in \
    bash sh sed awk gawk install mkdir cp rm ln cat expr basename dirname \
    tr grep sort uniq tee chmod touch head tail cut mv rmdir mktemp dd od wc cmp readlink cksum sleep
do
    prepare_signed_path_tool "$path_tool_name"
done
