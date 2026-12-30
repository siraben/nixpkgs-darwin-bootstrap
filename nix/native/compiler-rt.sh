# shellcheck shell=bash
# Build the two thin archives Clang looks up before libc++ exists.
set -eu -o pipefail
: "${src:?}" "${out:?}" "${CC:?}" "${CXX:?}" "${AR:?}" "${RANLIB:?}"
: "${SDKROOT:?}" "${MACOSX_DEPLOYMENT_TARGET:?}" "${NIX_BUILD_CORES:?}"
export src out CC CXX AR RANLIB SDKROOT MACOSX_DEPLOYMENT_TARGET

# Evaluate LLVM's generic and x86 source declarations without probing Xcode
# or configuring the other Darwin platforms. Run CMake in lib/builtins so
# its filter can see the C files replaced by x86_64 assembly.
rt="$src/compiler-rt"
sed -n '/^set(GENERIC_SOURCES$/,/^endif () # if (NOT MSVC)$/p' \
    "$rt/lib/builtins/CMakeLists.txt" > builtins.cmake
sed -n '/^set(PROFILE_SOURCES$/,/^ *)$/p' \
    "$rt/lib/profile/CMakeLists.txt" > profile.cmake

cat > sources.cmake << 'CMAKE'
cmake_minimum_required(VERSION 3.20)
list(APPEND CMAKE_MODULE_PATH "${rt}/cmake/Modules")
include(CompilerRTDarwinUtils)
set(HAVE_UNWIND_H ON)
include("${work}/builtins.cmake")
include("${work}/profile.cmake")

set(DARWIN_EXCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/Darwin-excludes")
darwin_find_excluded_builtins_list(excluded OS osx ARCH x86_64
    MIN_VERSION "$ENV{MACOSX_DEPLOYMENT_TARGET}")
darwin_filter_builtin_sources(builtins osx_x86_64 EXCLUDE excluded
    ${x86_64_SOURCES} ${BF16_SOURCES})
if(NOT "udivti3.c" IN_LIST builtins OR NOT "x86_64/floatundidf.S" IN_LIST builtins
   OR NOT "atomic_flag_clear.c" IN_LIST builtins
   OR NOT "InstrProfilingRuntime.cpp" IN_LIST PROFILE_SOURCES)
    message(FATAL_ERROR "compiler-rt source declarations changed")
endif()
list(LENGTH builtins builtin_count)
list(LENGTH PROFILE_SOURCES profile_count)
message(STATUS "Compiling ${builtin_count} Intel builtins and ${profile_count} profile sources")
list(JOIN builtins " " builtins)
list(JOIN PROFILE_SOURCES " " profile)
file(WRITE "${work}/sources.mk" "builtins := ${builtins}\nprofile := ${profile}\n")
CMAKE
work=$PWD
(
    cd "$rt/lib/builtins"
    cmake -Drt="$rt" -Dwork="$work" -P "$work/sources.cmake"
)

mkdir -p builtins/{cpu_model,i386,x86_64} profile "$out/lib/darwin"
cat > Makefile << 'MAKE'
include sources.mk
rt := $(src)/compiler-rt
target := -arch x86_64 -isysroot $(SDKROOT) -mmacosx-version-min=$(MACOSX_DEPLOYMENT_TARGET)
# Builtin diagnostics use __FILE__. Avoid retaining the LLVM source tree.
common := $(target) -fPIC -O3 -DNDEBUG -ffile-prefix-map=$(src)=.
# Clang 21 has both 16-bit floating types. Use their native register ABI.
builtinFlags := $(common) -fvisibility=hidden -DVISIBILITY_HIDDEN -fomit-frame-pointer \
    -DCOMPILER_RT_HAS_FLOAT16 -DCOMPILER_RT_HAS_BFLOAT16 \
    -I$(rt)/lib/builtins -I$(src)/third-party/siphash/include
profileFlags := $(common) -I$(rt)/lib -I$(rt)/include \
    -DCOMPILER_RT_HAS_ATOMICS=1 -DCOMPILER_RT_HAS_FCNTL_LCK=1 \
    -DCOMPILER_RT_HAS_FLOCK=1 -DCOMPILER_RT_HAS_UNAME=1
lib := $(out)/lib/darwin

all: $(lib)/libclang_rt.osx.a $(lib)/libclang_rt.profile_osx.a
$(lib)/libclang_rt.osx.a: $(addprefix builtins/,$(addsuffix .o,$(builtins)))
$(lib)/libclang_rt.profile_osx.a: $(addprefix profile/,$(addsuffix .o,$(profile)))
$(lib)/%.a:
	$(AR) --format=darwin rcD $@ $^
	$(RANLIB) -D $@

builtins/%.o: $(rt)/lib/builtins/%
	$(CC) $(builtinFlags) -c $< -o $@
profile/%.c.o: $(rt)/lib/profile/%.c
	$(CC) $(profileFlags) -c $< -o $@
profile/%.cpp.o: $(rt)/lib/profile/%.cpp
	$(CXX) $(profileFlags) -std=c++17 -nostdinc++ -fno-exceptions -fno-rtti -c $< -o $@
MAKE
make -rs -j"$NIX_BUILD_CORES" SHELL="$BASH" all

(
    cd "$out/lib"
    ln -s darwin/libclang_rt.{,profile_}osx.a .
)

# The SDK already exports many builtins. Exercise a pair absent from
# libSystem and confirm that Clang found both archives on its own.
cat > half.c << 'EOF_C'
extern __bf16 __truncsfbf2(float);
extern float __extendbfsf2(__bf16);
int main(void) { return __extendbfsf2(__truncsfbf2(3.5f)) != 3.5f; }
EOF_C
"$CC" -arch x86_64 -isysroot "$SDKROOT" -resource-dir "$out" \
    -fprofile-instr-generate -Wl,-adhoc_codesign,-map,half.map half.c -o half
grep -Fq 'libclang_rt.osx.a(truncsfbf2.c.o)' half.map
grep -Fq 'libclang_rt.profile_osx.a(InstrProfilingRuntime.cpp.o)' half.map
llvm-otool -l half > commands
grep -q LC_CODE_SIGNATURE commands
LLVM_PROFILE_FILE="$PWD/half.profraw" ./half
test -s half.profraw
