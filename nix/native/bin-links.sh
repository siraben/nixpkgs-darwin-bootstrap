# shellcheck shell=bash
# Install after Bash, the file tools and the packaged Clang driver.
set -eu -o pipefail
: "${llvm:?}" "${out:?}" "${arch:?}" "${sdkVersion:?}" "${MACOSX_DEPLOYMENT_TARGET:?}"
(
    cd "$out/bin"
    for tool in "$llvm/bin/"{llvm-*,lld,ld64.lld,dsymutil}; do
        test -x "$tool"
        ln -s "$tool" .
    done

    # Several LLVM tools dispatch on argv[0]. For example, otool is
    # llvm-objdump, while strip and install_name_tool are llvm-objcopy.
    for name in ar nm objcopy objdump size strings strip otool lipo \
        libtool install_name_tool dwarfdump c++filt addr2line; do
        case "$name" in
            libtool) tool=llvm-libtool-darwin ;;
            install_name_tool) tool=llvm-install-name-tool ;;
            c++filt) tool=llvm-cxxfilt ;;
            *) tool=llvm-$name ;;
        esac
        test -x "$tool"
        ln -s "$tool" "$name"
    done

    # Match the assembler used by Nixpkgs darwin.binutils-unwrapped.
    cat > as << EOF
#!$out/bin/bash
exec "$out/bin/clang" -x assembler -integrated-as -c "\$@"
EOF

    # GNU libtool can ask ranlib to refresh the index timestamp with -t.
    # LLVM writes deterministic archives, so rebuild the index instead.
    cat > ranlib << EOF
#!$out/bin/bash
if [[ \${1:-} == -t ]]; then shift; fi
exec "$out/bin/llvm-ranlib" "\$@"
EOF

    # A symlink named "ld" would select LLD's ELF driver. Its Mach-O
    # driver also needs an explicit architecture and platform.
    {
        printf '#!%s/bin/bash\n' "$out"
        printf 'bin=%q\narch=%q\nsdk=%q\nminimum=%q\n' "$out/bin" "$arch" \
            "$sdkVersion" "$MACOSX_DEPLOYMENT_TARGET"
        cat << 'EOF'
set -eu
minimum=${MACOSX_DEPLOYMENT_TARGET:-$minimum}
# Nixpkgs ld-wrapper.sh emits one shell-escaped argument per line. Read
# only that format here. Ordinary response files belong to LLD.
params=("$@")
response=
if [[ $# == 1 && $1 == @"${TMPDIR:-/tmp}"/ld-params.* ]]; then
    response=${1#@}
    mapfile -t params < "$response"
fi

# ld64.lld accepts legacy flags but ignores the requested versions.
args=()
sysroot=${SDKROOT:-}
for ((i = 0; i < ${#params[@]}; ++i)); do
    if [[ ${params[i]} == -syslibroot ]]; then sysroot=; fi
    case "${params[i]}" in
        -macosx_version_min | -macos_version_min) minimum=${params[++i]:?missing deployment target} ;;
        -sdk_version) sdk=${params[++i]:?missing SDK version} ;;
        *) args+=("${params[i]}") ;;
    esac
done

# A stand-alone -v is a version query, even after Nix adds its defaults.
if [[ ${#args[@]} == 1 && ${args[0]} == -v ]] ||
    [[ ${#args[@]} == 5 && ${args[0]} == -platform_version && ${args[4]} == -v ]]; then
    exec "$bin/ld64.lld" --version
fi
# Explicit settings in the caller's arguments take precedence.
defaults=(-arch "$arch" -platform_version macos "$minimum" "$sdk")
if [[ -n $sysroot ]]; then defaults+=(-syslibroot "$sysroot"); fi
if [[ -z $response ]]; then
    exec "$bin/ld64.lld" "${defaults[@]}" "${args[@]}"
elif ((${#args[@]} == ${#params[@]})); then
    exec "$bin/ld64.lld" "${defaults[@]}" "$@"
fi

# Preserve the wrapper's quoting and stay below the kernel's argv limit.
tmp=$("$bin/mktemp")
trap '"$bin/rm" -f -- "$tmp"' EXIT
printf '%s\n' "${args[@]}" > "$tmp"
"$bin/ld64.lld" "${defaults[@]}" "@$tmp"
EOF
    } > ld
    chmod +x as ranlib ld
)
