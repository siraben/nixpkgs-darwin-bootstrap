# shellcheck shell=bash
# GCC emits Darwin assembly. Translate it for TinyCC, always using stdin
# so a temporary file name cannot enter the ELF symbol table.
set -euo pipefail
: "${filter:?}" "${tcc:?}"
out=a.out
while [ "$#" -gt 0 ]; do
    case "$1" in
        -o)
            shift
            out=$1
            ;;
        -arch) shift ;;
        -force_cpusubtype_ALL | -) ;;
        -*)
            echo "unexpected assembler option $1" >&2; exit 1
            ;;
        *) exec < "$1" ;;
    esac
    shift
done
"$filter" | "$tcc" -x assembler -c - -o "$out"
