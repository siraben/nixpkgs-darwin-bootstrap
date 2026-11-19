#!/usr/bin/env bash
# Source this file from a Darwin Nix builder before a high-exec-rate build.
#
# x86_64 bootstrap tools in the Nix store can be unsigned.  On Apple Silicon,
# every launch of such a tool asks taskgated to consult DetachedSignatures.
# macOS 26.3 leaks IPC vouchers on that path and can panic after a sufficiently
# large parallel build.  Ad-hoc signing a writable copy changes only Mach-O
# execution metadata; the copied program remains the exact compiler/build-tool
# input selected by the derivation.  This is a host execution-compatibility
# boundary, not a source translator or a replacement compiler.

prepare_signed_build_tool() {
  tool_name="$1"
  source_tool="$2"
  target_tool="$DARWIN_SIGNED_BUILD_TOOLS/$tool_name"

  test -x "$source_tool"
  /bin/cp -L "$source_tool" "$target_tool"
  /bin/chmod u+w,go-w "$target_tool"
  /usr/bin/codesign --force --sign - --timestamp=none "$target_tool" >/dev/null
  /usr/bin/codesign --verify --strict "$target_tool"
}

# Some cctools executables are multi-call programs: ranlib is libtool with
# a different argv[0]. Namespace copies by directory, never by renaming them.
prepare_signed_cctools() {
  cctools_source="$1"
  signing_tools_source="$2"
  DARWIN_SIGNED_CCTOOLS="$DARWIN_SIGNED_BUILD_TOOLS/cctools"
  DARWIN_SIGNED_SIGNING_TOOLS="$DARWIN_SIGNED_BUILD_TOOLS/signing"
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
  prepare_signed_build_tool "$path_tool_name" "$source_path_tool"
}

# Callers retaining generated Makefiles must choose a persistent output path.
# Other callers can keep copies private to this build directory.
DARWIN_SIGNED_BUILD_TOOLS="${DARWIN_SIGNED_BUILD_TOOLS:-$PWD/.darwin-signed-build-tools}"
export DARWIN_SIGNED_BUILD_TOOLS
/bin/mkdir -p "$DARWIN_SIGNED_BUILD_TOOLS"

# These are the exact stdenv tools already selected for this derivation.  A
# private directory avoids mutating their immutable Nix-store inputs.
for path_tool_name in \
  bash sh make sed awk gawk install mkdir cp rm ln cat expr basename dirname \
  tr grep sort uniq tee chmod touch head tail cut mv rmdir mktemp dd od wc cmp
do
  prepare_signed_path_tool "$path_tool_name"
done
