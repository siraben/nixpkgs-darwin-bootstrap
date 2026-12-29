# shellcheck shell=bash
# The installer prepends the Bash interpreter, target, version, SDK and ld.
set -eo pipefail
: "${target:?}" "${version:?}" "${sdk:?}" "${ld:?}"
root=$(cd "$(dirname "$0")/.." && pwd)
tools="$root/libexec/gcc/$target/$version"
runtime="$root/lib/gcc/$target/$version"
driver="$tools/xgcc"
args=(-B"$tools/" -B"$runtime/" --sysroot="$root/$target")
libs=(-lgcc)
if [ "${0##*/}" = g++ ]; then
    driver="$tools/xg++"
    cxx="$root/include/c++/$version"
    args+=(-nostdinc++ -isystem "$cxx" -isystem "$cxx/$target")
    libs+=(-lstdc++ -lsupc++)
fi
args+=(-isystem "$root/$target/include" -isystem "$sdk/usr/include")

# Run the actual preprocessor and compiler, including configure probes.
# Only the final Mach-O link needs a separate driver.
for arg in "$@"; do
    case "$arg" in
        -E | -c | -S | -M | -MM | -fsyntax-only | -dump* | -print-* | --version | --help | -###)
            exec "$driver" "${args[@]}" "$@"
            ;;
    esac
done
if [ "$#" -le 1 ]; then
    case "${1:-}" in
        '' | -v | -V | -qversion) exec "$driver" "${args[@]}" "$@" ;;
    esac
fi

out=a.out
sources=()
inputs=()
link=()
while [ "$#" -gt 0 ]; do
    arg=$1
    shift
    case "$arg" in
        -o)
            out=${1:?missing output name}; shift
            ;;
        -o*) out=${arg#-o} ;;
        -I | -D | -U | -B | -x | -include | -imacros | -isystem | -isysroot | -iquote | -idirafter | -MF | -MT | -MQ | -Xpreprocessor | -Xassembler | -arch | --param)
            args+=("$arg" "${1:?missing value for $arg}"); shift
            ;;
        -L | -l | -framework | -F)
            link+=("$arg" "${1:?missing value for $arg}"); shift
            ;;
        -L* | -l* | -F* | -dynamiclib) link+=("$arg") ;;
        -Wl,*)
            IFS=, read -r -a flags <<< "${arg#-Wl,}"
            link+=("${flags[@]}")
            ;;
        -Xlinker)
            link+=("${1:?missing linker argument}"); shift
            ;;
        -nostartfiles) ;;
        -nostdlib | -nodefaultlibs) libs=() ;;
        *.o | *.a | *.dylib) inputs+=("$arg") ;;
        - | *.c | *.i | *.ii | *.cc | *.cxx | *.cpp | *.C | *.s | *.S) sources+=("$arg") ;;
        -*) args+=("$arg") ;;
        *)
            echo "unsupported bootstrap link input: $arg" >&2; exit 1
            ;;
    esac
done

# Parse every option first. In particular, -D and -I can follow the source.
if [ "${#sources[@]}" -gt 0 ]; then
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/gcc-modern.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    for source in "${sources[@]}"; do
        obj="$tmp/${#inputs[@]}.o"
        "$driver" "${args[@]}" -c "$source" -o "$obj"
        inputs+=("$obj")
    done
fi
if [ "${#inputs[@]}" -eq 0 ]; then
    echo 'bootstrap compiler: no link inputs' >&2
    exit 1
fi

case " ${link[*]} " in
    *' -syslibroot '*) ;;
    *) link+=(-syslibroot "$sdk") ;;
esac
if [ "${#libs[@]}" -gt 0 ]; then
    case " ${link[*]} " in
        *' -lSystem '*) ;;
        *) link+=(-lSystem) ;;
    esac
    link+=(-L"$runtime" -L"$root/lib" "${libs[@]}")
fi
"$ld" -adhoc_codesign "${inputs[@]}" "${link[@]}" -o "$out"
