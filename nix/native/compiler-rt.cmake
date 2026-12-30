cmake_minimum_required(VERSION 3.20)
project(seed-compiler-rt LANGUAGES C CXX ASM)
set(CMAKE_CXX_STANDARD 17)

# The declarations include the architecture-specific assembly rules.
# LLVM creates a separate object per atomic operation, size and order.
set(arch "${CMAKE_OSX_ARCHITECTURES}")
set(rt "$ENV{src}/compiler-rt")
list(APPEND CMAKE_MODULE_PATH "${rt}/cmake/Modules")
include(CompilerRTDarwinUtils)
set(HAVE_UNWIND_H ON)
set(COMPILER_RT_HAS_AARCH64_SME ON)
include(builtins.cmake)
include(profile.cmake)

set(DARWIN_EXCLUDE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/Darwin-excludes")
darwin_find_excluded_builtins_list(excluded OS osx ARCH ${arch}
    MIN_VERSION "${CMAKE_OSX_DEPLOYMENT_TARGET}")
darwin_filter_builtin_sources(builtins osx_${arch} EXCLUDE excluded
    ${${arch}_SOURCES} ${BF16_SOURCES})
if((arch STREQUAL x86_64 AND NOT "x86_64/floatundidf.S" IN_LIST builtins)
   OR (arch STREQUAL arm64 AND NOT "aarch64/arm_apple_sme_abi.s" IN_LIST builtins)
   OR NOT "udivti3.c" IN_LIST builtins OR NOT "atomic_flag_clear.c" IN_LIST builtins
   OR NOT "InstrProfilingRuntime.cpp" IN_LIST PROFILE_SOURCES)
    message(FATAL_ERROR "compiler-rt source declarations changed")
endif()
list(LENGTH builtins builtin_count)
list(LENGTH PROFILE_SOURCES profile_count)
message(STATUS "Compiling ${builtin_count} ${arch} builtins and ${profile_count} profile sources")

# __FILE__ appears in diagnostics in both source trees.
set(CMAKE_ARCHIVE_OUTPUT_DIRECTORY "$ENV{out}/lib/darwin")
add_compile_options(-fPIC "-ffile-prefix-map=$ENV{src}=."
    "-ffile-prefix-map=${CMAKE_CURRENT_SOURCE_DIR}=./compiler-rt/lib/builtins"
    "$<$<COMPILE_LANGUAGE:CXX>:-nostdinc++;-fno-exceptions;-fno-rtti>")

add_library(clang_rt.osx STATIC ${builtins})
target_compile_options(clang_rt.osx PRIVATE -fvisibility=hidden -fomit-frame-pointer)
# Match libSystem. The half helpers take and return 16-bit integers,
# while the bfloat helpers use the floating-point calling convention.
target_compile_definitions(clang_rt.osx PRIVATE VISIBILITY_HIDDEN COMPILER_RT_HAS_BFLOAT16)
target_include_directories(clang_rt.osx PRIVATE . "$ENV{src}/third-party/siphash/include")
if(arch STREQUAL arm64)
    target_compile_definitions(clang_rt.osx PRIVATE HAS_ASM_LSE)
    # Despite its lowercase suffix this file includes assembly.h.
    set_property(SOURCE aarch64/arm_apple_sme_abi.s APPEND PROPERTY
        COMPILE_OPTIONS -x assembler-with-cpp)
endif()

list(TRANSFORM PROFILE_SOURCES PREPEND "${rt}/lib/profile/")
add_library(clang_rt.profile_osx STATIC ${PROFILE_SOURCES})
target_include_directories(clang_rt.profile_osx PRIVATE "${rt}/lib" "${rt}/include")
target_compile_definitions(clang_rt.profile_osx PRIVATE COMPILER_RT_HAS_ATOMICS=1
    COMPILER_RT_HAS_FCNTL_LCK=1 COMPILER_RT_HAS_FLOCK=1 COMPILER_RT_HAS_UNAME=1)
