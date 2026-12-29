#!/usr/bin/env bash
# TinyCC compiled both GCC front ends. Build only the C++ runtime here.
# Start with clean configure probes and the Mach-O libgcc just built.
set -euo pipefail
: "${out:?set the compiler output directory}"

source_tree=$1
runtime=$2
headers=$3
version=$4
sdk=$5
recipe=$6

target=x86_64-apple-darwin
compiler="$runtime/libexec/gcc/$target/$version"
libgcc="$runtime/lib/gcc/$target/$version"
share="$out/share/darwin-bootstrap"
mkdir -p "$share" "$out/bin" "$out/lib/gcc/$target" build
ln -s "$libgcc" "$out/lib/gcc/$target/$version"
cd build

export LC_ALL=C MACOSX_DEPLOYMENT_TARGET=10.8 ZERO_AR_DATE=1
unset CPATH C_INCLUDE_PATH CPLUS_INCLUDE_PATH OBJC_INCLUDE_PATH
flags="-B$compiler/ -nostdinc -isystem $headers"
export CC="$compiler/xgcc $flags" CXX="$compiler/g++ $flags"
export CPP="$CC -E" CXXCPP="$CXX -E"
export CFLAGS=-g0 CXXFLAGS=-g0
export LDFLAGS="-nostartfiles -nodefaultlibs -L$libgcc -lgcc -Wl,-adhoc_codesign,-syslibroot,$sdk -lSystem"

# Check what each preprocessor actually searches. The SDK supplies
# libSystem to ld. No SDK header should pass a configure check.
check_header_search() {
    local lang=$1 command=$2 line in_list=0 found=0
    local log="$share/libstdcxx-headers.$lang.log"
    printf '#include <stddef.h>\n' > "headers.$lang"
    # Match configure, which splits the preprocessor command into words.
    # shellcheck disable=SC2086
    $command -v "headers.$lang" > /dev/null 2> "$log" || {
        cat "$log" >&2
        return 1
    }
    while IFS= read -r line; do
        case "$line" in
            '#include <...> search starts here:')
                in_list=1; continue
                ;;
            'End of search list.') break ;;
        esac
        [ "$in_list" = 1 ] || continue
        if [ "$line" != " $headers" ]; then
            echo "unexpected $lang include directory:$line" >&2
            return 1
        fi
        found=1
    done < "$log"
    [ "$found" = 1 ] && [ "$line" = 'End of search list.' ]
}
check_header_search c "$CPP"
check_header_search cc "$CXXCPP"

if ! "$BASH" "$recipe" "$source_tree/libstdc++-v3" "$out" > "$share/libstdcxx.log" 2>&1; then
    tail -n 50 "$share/libstdcxx.log" >&2
    if [ -f config.log ]; then tail -n 30 config.log >&2; fi
    exit 1
fi

# Install the headers and two static archives. Leave libtool's metadata,
# documentation, tests and build directories outside the distribution.
"$MAKE" -C include install-data MAKEINFO=true > "$share/install-headers.log"
"$MAKE" -C libsupc++ install-data MAKEINFO=true >> "$share/install-headers.log"
cp src/.libs/libstdc++.a libsupc++/.libs/libsupc++.a "$out/lib/"
cp libstdc++.members "$share/"

# Use the same drivers for later builds. Keep the C++ search directories
# ahead of the C headers so that include_next reaches the correct file.
{
    echo "#!$BASH"
    printf 'compiler=%q\nlibgcc=%q\nheaders=%q\nsdk=%q\n' "$compiler" "$libgcc" "$headers" "$sdk"
    printf 'root=%q\ntarget=%q\nversion=%q\n' "$out" "$target" "$version"
    cat "$7"
} > "$out/bin/gcc"
chmod +x "$out/bin/gcc"
ln -s gcc "$out/bin/g++"

# Require a real C++ library call, a separate compile and a Darwin link.
cat > cxx-smoke.cc << 'CPP'
#include <string>
int main() {
    std::string word("bootstrap");
    return word.size() == 9 ? 42 : 1;
}
CPP
"$out/bin/g++" --version > "$share/g++-version.stdout"
"$out/bin/g++" -c cxx-smoke.cc -o "$share/cxx-smoke.o"
"$out/bin/g++" "$share/cxx-smoke.o" -Wl,-map,cxx.map -o "$share/cxx-smoke"
grep -Fq "$out/lib/libstdc++.a(" cxx.map
status=0
"$share/cxx-smoke" || status=$?
test "$status" = 42
