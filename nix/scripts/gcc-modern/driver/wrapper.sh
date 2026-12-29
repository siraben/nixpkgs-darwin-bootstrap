# shellcheck shell=bash
# The installer supplies the interpreter, target, version and SDK.
set -eu
: "${target:?}" "${version:?}" "${sdk:?}"
root=$(cd "${0%/*}/.." && pwd)
tools="$root/libexec/gcc/$target/$version"
runtime="$root/lib/gcc/$target/$version"
config="$root/share/darwin-bootstrap"

# Keep the SDK and this compiler's headers independent of the caller's
# developer tools. Let GCC parse the command line and drive the link.
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH LIBRARY_PATH
export MACOSX_DEPLOYMENT_TARGET=${MACOSX_DEPLOYMENT_TARGET:-10.15}
driver="$tools/xgcc"
args=(-B"$tools/" -B"$runtime/" -L"$root/lib" --sysroot="$sdk" -specs="$config/darwin.specs")
if [ "${0##*/}" = g++ ]; then
    driver="$tools/xg++"
    cxx="$root/include/c++/$version"
    args+=(-nostdinc++ -isystem "$cxx" -isystem "$cxx/$target")
fi
if [ -d "$config/sys" ]; then
    args+=(-isystem "$config")
fi
exec "$driver" "${args[@]}" -isystem "$sdk/usr/include" "$@"
