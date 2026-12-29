#!/usr/bin/env bash
# Sign the selected Nixpkgs utilities without modifying store inputs.
# Keep the command names intact. Some multicall tools dispatch on argv[0].
: "${out:?signed build tools need a private output directory}"

prepare_signed_build_tool() {
    tool_name="$1"
    source_tool="$2"
    target_tool="$out/$tool_name"

    test -x "$source_tool"
    /bin/cp -L "$source_tool" "$target_tool"
    /bin/chmod u+w,go-w "$target_tool"
    /usr/bin/codesign --force --sign - --timestamp=none "$target_tool" > /dev/null
    /usr/bin/codesign --verify --strict "$target_tool"
}
