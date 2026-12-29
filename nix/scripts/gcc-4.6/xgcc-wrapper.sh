#!/usr/bin/env bash
set -eo pipefail

cc1=${GCC46_PHASE36_CC1:?}
as_filter=${GCC46_PHASE36_AS:?}
assemble() {
  "$as_filter" < "$1" > "$tmpdir/filtered.s"
  "${GCC46_PHASE36_TCC:?}" -c "$tmpdir/filtered.s" -o "$2"
}
version=${GCC46_PHASE36_VERSION:?}

mode=link
out=
input=
compiler_args=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    -print-multi-directory|-print-multi-os-directory)
      echo .
      exit 0
      ;;
    --version|-dumpversion)
      echo "xgcc (GCC) $version"
      exit 0
      ;;
    -v)
      compiler_args+=("-version")
      shift
      ;;
    -E)
      mode=preprocess
      shift
      ;;
    -S)
      mode=assembly
      shift
      ;;
    -c)
      mode=object
      shift
      ;;
    -o)
      out=$2
      shift 2
      ;;
    -o*)
      out=${1#-o}
      shift
      ;;
    -B|-isystem|-iquote|-idirafter|-include|-imacros|-MF|-MT|-MQ)
      case "$1" in
        -B) ;;
        *) compiler_args+=("$1" "$2") ;;
      esac
      shift 2
      ;;
    -B*|-pipe|-dynamic|-static|--sysroot=*)
      shift
      ;;
    -I*|-D*|-U*|-O*|-g*|-f*|-m*|-W*|-std=*|-ansi|-pedantic|-nostdinc)
      compiler_args+=("$1")
      shift
      ;;
    -M|-MM|-MD|-MMD|-MP)
      compiler_args+=("$1")
      shift
      ;;
    *.c|*.i|*.s|*.S)
      input=$1
      shift
      ;;
    *)
      shift
      ;;
  esac
done

if [ -z "$input" ]; then
  echo "xgcc-bootstrap: no input files" >&2
  exit 1
fi

case "$input" in
  /*) ;;
  *) input="$PWD/$input" ;;
esac

# The caller supplies the prepared headers with -isystem. Do not consult
# ambient Darwin include/framework paths, even for configure's empty probes.
common_args=(
  -quiet
  -nostdinc
  -D__DYNAMIC__
  -fPIC
  -mmacosx-version-min=10.6
  -mtune=core2
  "${compiler_args[@]}"
)

case "$mode" in
  preprocess)
    if [ -n "$out" ]; then
      exec "$cc1" -E "${common_args[@]}" "$input" -o "$out"
    fi
    exec "$cc1" -E "${common_args[@]}" "$input"
    ;;
  assembly)
    [ -n "$out" ] || out="${input%.*}.s"
    exec "$cc1" "${common_args[@]}" "$input" -o "$out"
    ;;
  object|link)
    if [ -z "$out" ]; then
      if [ "$mode" = link ]; then
        out=a.out
      else
        out="${input%.*}.o"
      fi
    fi
    tmpdir="$(mktemp -d "${TMPDIR:-/tmp}/gcc46-xgcc.XXXXXX")"
    trap 'rm -rf "$tmpdir"' EXIT HUP INT TERM
    case "$input" in
      *.s) asm="$input" ;;
      *)
        asm="$tmpdir/input.s"
        "$cc1" "${common_args[@]}" "$input" -o "$asm"
        ;;
    esac
    if [ "$mode" = link ]; then
      assemble "$asm" "$tmpdir/input.o"
      "$GCC46_PHASE36_TCC" "$tmpdir/input.o" -o "$out"
    else
      assemble "$asm" "$out"
    fi
    ;;
esac
