# shellcheck shell=bash
# The installer supplies a pinned Bash and absolute compiler, SDK and
# header paths. GCC's own driver handles parsing, compilation and assembly.
set -eu
: "${compiler:?}" "${libgcc:?}" "${headers:?}" "${sdk:?}" "${root:?}" "${target:?}" "${version:?}"
export MACOSX_DEPLOYMENT_TARGET=10.8
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH
driver=$compiler/xgcc
includes=()
libs=()
if [ "${0##*/}" = g++ ]; then
    driver=$compiler/g++
    cxx=$root/include/c++/$version
    includes=(-isystem "$cxx" -isystem "$cxx/$target")
    libs=(-L"$root/lib" -lstdc++ -lsupc++)
fi
args=(-B"$compiler/" -B"$libgcc/" -nostdinc "${includes[@]}")
for arg; do
    case "$arg" in
        -c | -S | -E | -M | -MM | -fsyntax-only | -nostdlib | -nodefaultlibs | --version | --help | -dump* | -print-* | -###)
            exec "$driver" "${args[@]}" "$@" -isystem "$headers"
            ;;
    esac
done
if [ "$#" -eq 1 ] && [ "$1" = -v ]; then exec "$driver" -v; fi
# The Intel linker otherwise emits unsigned programs. Embed a signature
# before these generators and compiler drivers run under Rosetta.
exec "$driver" "${args[@]}" "$@" -isystem "$headers" \
    -nostartfiles -nodefaultlibs "${libs[@]}" -L"$libgcc" -lgcc -Wl,-adhoc_codesign,-syslibroot,"$sdk" -lSystem
