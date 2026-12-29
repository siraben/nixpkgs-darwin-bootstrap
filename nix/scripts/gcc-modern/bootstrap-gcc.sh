#!/usr/bin/env bash
set -euo pipefail

source_dir=$1
compiler=$2
make_in=$3
driver_body=$4
cctools=$5
out=$6
version=$7
label=$8

target=x86_64-apple-darwin
bootstrap_share="$out/share/darwin-bootstrap"

mkdir -p src build "$out" "$bootstrap_share"
if [ "${GCC_MODERN_CLEAN:-0}" = 1 ]; then
  rm -rf src build
  mkdir -p src build
fi
if [ ! -f src/configure ]; then
  cp -R "$source_dir/." src/
fi
chmod -R u+w src
for generated_subdir in gmp mpfr mpc isl; do
  if [ -d "src/$generated_subdir" ]; then
    find "src/$generated_subdir" -type f \( -name 'aclocal.m4' -o -name 'configure' -o -name 'Makefile.in' \) -exec touch {} +
    find "src/$generated_subdir" -type f \( -name 'configure.ac' -o -name 'Makefile.am' -o -name '*.m4' \) -exec touch -t 200001010000 {} +
  fi
done
## Deterministic GCC source/configure edits (C++ guards, Darwin spec
## fixes, disabled selftests, glibc-version stubs, float128-off): a
## committed per-version patch applied by the chain-built gnupatch.  No
## host compiler is needed to generate or apply this patch.
gcc_source_patch="$GCC_MODERN_SOURCE_PATCHES/gcc-$version-source-edits.patch"
if [ "${GCC_MODERN_RESUME:-0}" != 1 ] || [ ! -e src/.bootstrap-patched ]; then
  ( cd src && "${GNUPATCH:?}" -p1 < "$gcc_source_patch" )
  touch src/.bootstrap-patched
fi

## GCC ships pre-generated flex/bison outputs (e.g. gcc/gengtype-lex.c from
## gengtype-lex.l), but flex/bison are not build inputs.  `cp -R` gives the
## staged files near-identical mtimes, so make can decide the source (.l/.y)
## is newer and try to regenerate the .c — flex/bison are missing (exit 127),
## the (ignored) rule then truncates/removes the shipped .c, and the next
## step dies with "gengtype-lex.c: No such file or directory".  Make every
## shipped generated file decisively newer than its source so make never runs
## flex/bison; the committed .c is byte-identical to what they'd emit, so this
## doesn't change what gets compiled.
## best-effort: `set +e` + `|| true` so a no-match `[ -f ]` (e.g. a .y with no
## shipped .hh) can't trip the script's `set -euo pipefail`.
( set +e
  cd src
  find . -name '*.l' -type f 2>/dev/null | while IFS= read -r l; do
    c="${l%.l}.c"; [ -f "$c" ] && { touch -t 200001010000 "$l"; touch "$c"; }
  done
  find . -name '*.y' -type f 2>/dev/null | while IFS= read -r y; do
    for o in "${y%.y}.c" "${y%.y}.cc" "${y%.y}.h" "${y%.y}.hh"; do
      [ -f "$o" ] && { touch -t 200001010000 "$y"; touch "$o"; }
    done
  done ) || true

if [ ! -x "$compiler/bin/g++" ]; then
  echo "$label requires a bootstrapped C++ compiler at $compiler/bin/g++" >&2
  exit 1
fi

cd build

if [ -z "${GCC_MODERN_PREPARED_SYSROOT:-}" ]; then
  echo "$label requires GCC_MODERN_PREPARED_SYSROOT (the committed bootstrap-sysroot headers)" >&2
  exit 1
fi
sysroot="$PWD/bootstrap-sysroot"
rm -rf "$sysroot"
mkdir -p "$sysroot/include"
## The bootstrap sysroot is a committed, fully-prepared header set
## (bootstrap/headers/gcc-modern-sysroot): the tcc headers plus
## the C++ extern-C guards and missing declarations the modern GCC build
## needs.  No host perl edits headers at build time; see
## nix/scripts/gcc-modern/regen-gcc-modern-sysroot.sh for how it is derived.
cp -R "$GCC_MODERN_PREPARED_SYSROOT/." "$sysroot/include/"
chmod -R u+w "$sysroot"

sdk=${GCC_MODERN_SDK_PATH:?provide the target SDK}
cc="$compiler/bin/gcc"
cxx="$compiler/bin/g++"
gcc_lib_dir="$compiler/lib/gcc/$target/$("$cc" -dumpversion 2>/dev/null || true)"
if [ ! -d "$gcc_lib_dir" ]; then
  gcc_lib_dir=$(find "$compiler/lib/gcc/$target" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -1)
fi
if [ -z "$gcc_lib_dir" ] || [ ! -d "$gcc_lib_dir" ]; then
  echo "$label cannot find a GCC runtime directory under $compiler/lib/gcc/$target" >&2
  exit 1
fi
bootstrap_link_flags="-nostartfiles -nodefaultlibs -L$gcc_lib_dir -L$compiler/lib -lgcc -lstdc++ -lsupc++ -Wl,-syslibroot,$sdk -lSystem"
# Build tools and target sources use the previous compiler, including
# generated sources and configure checks. GCC 4.6 needs the staged headers.
build_flags=$bootstrap_link_flags
if [ "$label" = gcc10 ]; then
  build_flags="-isystem $sysroot/include $build_flags"
fi
export CC="$cc"
export CXX="$cxx"
export CC_FOR_BUILD="$cc $build_flags"
export CXX_FOR_BUILD="$cxx $build_flags"
export CPP_FOR_BUILD="$CC_FOR_BUILD -E"
export CPP="$CC -E"
export CXXCPP="$CXX -E"
export AR="$cctools/bin/ar"
export AS="${GCC_MODERN_AS:?provide the target assembler}"
export LD="${GCC_MODERN_LD:?provide the target linker}"
export NM="$cctools/bin/nm"
export RANLIB="$cctools/bin/ranlib"
export STRIP="$cctools/bin/strip"
export LIPO="$cctools/bin/lipo"
export OTOOL="$cctools/bin/otool"
export PATH="$compiler/bin:${AS%/*}:${LD%/*}:$cctools/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=10.8
bootstrap_include_flags="-isystem $sysroot/include"
default_cxx_standard=
printf '\n' > standard.cc
for cxx_standard in -std=c++14 -std=c++11 -std=c++0x; do
  if "$cxx" "$cxx_standard" -E standard.cc >/dev/null 2>&1; then
    default_cxx_standard="$cxx_standard"
    break
  fi
done
export CPPFLAGS="${GCC_MODERN_CPPFLAGS:-$bootstrap_include_flags}"
export CFLAGS="${GCC_MODERN_CFLAGS:--O2 -g0}"
export CXXFLAGS="${GCC_MODERN_CXXFLAGS:--O2 -g0 $default_cxx_standard}"
export CFLAGS_FOR_BUILD="${GCC_MODERN_CFLAGS_FOR_BUILD:--O2 -g0 -Wno-error=format-security -Wno-unknown-warning-option -Wno-error=implicit-function-declaration}"
export CXXFLAGS_FOR_BUILD="${GCC_MODERN_CXXFLAGS_FOR_BUILD:--O2 -g0 $default_cxx_standard -Wno-error=format-security -Wno-unknown-warning-option -Wno-error=implicit-function-declaration}"
export CFLAGS_FOR_TARGET="${GCC_MODERN_CFLAGS_FOR_TARGET:--O2 -g0}"
export CXXFLAGS_FOR_TARGET="${GCC_MODERN_CXXFLAGS_FOR_TARGET:--O2 -g0}"
export LDFLAGS="${GCC_MODERN_LDFLAGS:-$bootstrap_link_flags}"
export LDFLAGS_FOR_BUILD="${GCC_MODERN_LDFLAGS_FOR_BUILD:-}"
export GMP_CONFIGURE_ARGS="--disable-assembly"
export CPPFLAGS_FOR_TARGET="-isystem $sysroot/include"
make_escape() {
  printf '%s\n' "$1" | sed 's/[\/&]/\\&/g'
}
build_cflags_make_escaped="$(make_escape "$CFLAGS_FOR_BUILD")"
build_cxxflags_make_escaped="$(make_escape "$CXXFLAGS_FOR_BUILD")"
build_ldflags_make_escaped="$(make_escape "$LDFLAGS_FOR_BUILD")"
if [ -f ../src/gcc/configure ]; then
  perl -0pi \
    -e "s@^BUILD_CFLAGS='\\\$\\(ALL_CFLAGS\\)'\$@BUILD_CFLAGS='\\\$\\(INTERNAL_CFLAGS\\) \\\$\\(T_CFLAGS\\) $build_cflags_make_escaped'@m;" \
    -e "s@^BUILD_CXXFLAGS='\\\$\\(ALL_CXXFLAGS\\)'\$@BUILD_CXXFLAGS='\\\$\\(INTERNAL_CFLAGS\\) \\\$\\(T_CFLAGS\\) $build_cxxflags_make_escaped'@m;" \
    -e "s@^BUILD_LDFLAGS='\\\$\\(LDFLAGS\\)'\$@BUILD_LDFLAGS='$build_ldflags_make_escaped'@m;" \
    ../src/gcc/configure
fi
if [ -f ../src/gcc/Makefile.in ]; then
  perl -0pi \
    -e 's#^(BUILD_CPPFLAGS= -I\. -I\$\(\@D\) -I\$\(srcdir\) -I\$\(srcdir\)/\$\(\@D\) \\\n\t\t-I\$\(srcdir\)/\.\./include (?:\@INCINTL\@|\$\(INCINTL\)) \$\(CPPINC\)) \$\(CPPFLAGS\)#$1#m;' \
    -e 's#\$\((?:BUILD_COMPILERFLAGS)\) \$\(BUILD_CPPFLAGS\)#\$(BUILD_COMPILERFLAGS) \$(CFLAGS-\$@) \$(BUILD_CPPFLAGS)#g;' \
    -e 's@^STMP_FIXINC[[:space:]]*=.*$@STMP_FIXINC =@m;' \
    -e 's@s-macro_list : .*?\n\t\$\(STAMP\) s-macro_list@s-macro_list :\n\t: > macro_list\n\t\$\(STAMP\) s-macro_list@s;' \
    -e 's@s-fixinc_list : .*?\n\t\$\(STAMP\) s-fixinc_list@s-fixinc_list :\n\techo ";" > fixinc_list\n\t\$\(STAMP\) s-fixinc_list@s' \
    ../src/gcc/Makefile.in
fi
export ac_cv_sizeof_char=1
export ac_cv_sizeof_short=2
export ac_cv_sizeof_int=4
export ac_cv_sizeof_long=8
export ac_cv_sizeof_void_p=8
export ac_cv_sizeof_double=8
export ac_cv_sizeof_long_double=16
export ac_cv_type_rlim_t=yes
export gcc_cv_have_decl_strsignal=yes
export libgcc_cv_dfp=no
export libgcc_cv_fixed_point=no
export glibc_version_major=0
export glibc_version_minor=0
export libgcc_cv_as_avx=yes
export libgcc_cv_as_lse=no
export libgcc_cv_init_priority=no
export gcc_cv_use_emutls=no

configure_flags=(
  --prefix="$out"
  --build="$target"
  --host="$target"
  --target="$target"
  --with-native-system-header-dir=/include
  --with-sysroot="$sysroot"
  --disable-bootstrap
  --disable-dependency-tracking
  --disable-libatomic
  --disable-libgomp
  --disable-libitm
  --disable-libbacktrace
  --disable-libquadmath
  --disable-libsanitizer
  --disable-libssp
  --disable-lto
  --disable-multilib
  --disable-plugin
  --disable-vtable-verify
  --disable-decimal-float
  --disable-libstdcxx-pch
  --with-glibc-version=0.0
  --disable-nls
  --disable-shared
  --disable-threads
  --enable-languages=c,c++
)

# Configure searches the source tree for bundled prerequisites before
# looking at --with-* paths. Remove them from the private source copy.
if [ -n "${GCC_MODERN_EXTERNAL_GMP:-}" ]; then
  configure_flags+=(--with-gmp="$GCC_MODERN_EXTERNAL_GMP")
  rm -rf ../src/gmp ../src/gmp-*
fi
if [ -n "${GCC_MODERN_EXTERNAL_MPFR:-}" ]; then
  configure_flags+=(--with-mpfr="$GCC_MODERN_EXTERNAL_MPFR")
  rm -rf ../src/mpfr ../src/mpfr-*
fi
if [ -n "${GCC_MODERN_EXTERNAL_MPC:-}" ]; then
  configure_flags+=(--with-mpc="$GCC_MODERN_EXTERNAL_MPC")
  rm -rf ../src/mpc ../src/mpc-*
fi
if [ -n "${GCC_MODERN_EXTERNAL_ISL:-}" ]; then
  configure_flags+=(--with-isl="$GCC_MODERN_EXTERNAL_ISL")
  rm -rf ../src/isl ../src/isl-*
else
  configure_flags+=(--without-isl)
fi

if [ "$label" = gcc-latest ]; then
  export ac_cv_prog_cc_c99=no
  export ac_cv_prog_cc_c89=no
  export ac_cv_prog_cc_stdc=no
  export ac_cv_prog_CPP="$CC -E"
  export ac_cv_header_stdc=yes
  export ac_cv_header_minix_config_h=no
  export ac_cv_header_process_h=no
  export ac_cv_header_sys_prctl_h=no
  export ac_cv_header_vfork_h=no
  export ac_cv_header_direct_h=no
  export ac_cv_header_malloc_h=no
  export ac_cv_header_sys_auxv_h=no
  export ac_cv_header_sys_locking_h=no
  export ac_cv_header_thread_h=no
  ## The SDK's spawn.h pulls sys/cdefs.h whose
  ## __has_cpp_attribute(clang::unsafe_buffer_usage) block (entered under
  ## _GNU_SOURCE) does not parse under gcc-10; libiberty's pex falls back
  ## to fork/exec without it.
  export ac_cv_header_spawn_h=no
  export gcc_cv_type_rlim_t=yes
  export ac_cv_header_sys_wait_h=yes
  export ac_cv_header_time=yes
  export ac_cv_sizeof_size_t=8
  export ac_cv_sizeof_long_long=8
  export ac_cv_type_long_long=yes
  export ac_cv_type_intptr_t=yes
  export ac_cv_type_uintptr_t=yes
  export ac_cv_type_ssize_t=yes
  export ac_cv_type_pid_t=yes
  export ac_cv_func_mmap_fixed_mapped=yes
  export ac_cv_func_strncmp_works=yes
  export ac_cv_func_fork_works=yes
  export ac_cv_func_vfork_works=yes
  export ac_cv_func_getpagesize=yes
fi

package_modern_compiler() {
  local gcc_build_dir="$PWD/gcc"
  local libstdcxx_build_dir="$PWD/$target/libstdc++-v3"
  local gcc_tool_dir="$out/libexec/gcc/$target/$version"
  local gcc_runtime_dir="$out/lib/gcc/$target/$version"

  test -x "$gcc_build_dir/xgcc"
  test -x "$gcc_build_dir/xg++"
  test -x "$gcc_build_dir/cc1"
  test -x "$gcc_build_dir/cc1plus"

  mkdir -p "$out/bin" "$gcc_tool_dir" "$gcc_runtime_dir" "$out/lib" "$out/include" "$out/$target"
  cp "$gcc_build_dir/xgcc" "$gcc_build_dir/xg++" "$gcc_build_dir/cc1" "$gcc_build_dir/cc1plus" "$gcc_tool_dir/"
  ln -sf "$AS" "$gcc_tool_dir/as"
  for tool in collect2 collect-ld nm; do
    if [ -e "$gcc_build_dir/$tool" ]; then
      cp "$gcc_build_dir/$tool" "$gcc_tool_dir/"
    fi
  done
  if [ -d "$gcc_build_dir/include" ]; then
    cp -R "$gcc_build_dir/include" "$gcc_runtime_dir/"
  fi
  if [ -d "$gcc_build_dir/include-fixed" ]; then
    cp -R "$gcc_build_dir/include-fixed" "$gcc_runtime_dir/"
  fi
  if [ -d "$gcc_lib_dir" ]; then
    find "$gcc_lib_dir" -maxdepth 1 -type f \
      ! -name specs \
      ! -name cc1 \
      ! -name cc1plus \
      -exec cp {} "$gcc_runtime_dir/" \;
  fi
  rm -f "$gcc_runtime_dir/specs" "$gcc_runtime_dir/cc1" "$gcc_runtime_dir/cc1plus"
  if [ -f "$libstdcxx_build_dir/src/.libs/libstdc++.a" ]; then
    cp "$libstdcxx_build_dir/src/.libs/libstdc++.a" "$out/lib/"
  elif [ -f "$compiler/lib/libstdc++.a" ]; then
    cp "$compiler/lib/libstdc++.a" "$out/lib/"
  fi
  if [ -f "$libstdcxx_build_dir/libsupc++/.libs/libsupc++.a" ]; then
    cp "$libstdcxx_build_dir/libsupc++/.libs/libsupc++.a" "$out/lib/"
  elif [ -f "$compiler/lib/libsupc++.a" ]; then
    cp "$compiler/lib/libsupc++.a" "$out/lib/"
  fi
  if [ -d "$libstdcxx_build_dir/include" ]; then
    mkdir -p "$out/include/c++"
    find "$out/include/c++" -mindepth 1 -maxdepth 1 -type d ! -name "$version" -exec rm -rf {} +
    rm -rf "$out/include/c++/$version"
    cp -RL "$libstdcxx_build_dir/include" "$out/include/c++/$version"
    find "$PWD/../src/libstdc++-v3/libsupc++" -maxdepth 1 -type f \
      \( -name '*.h' -o ! -name '*.*' \) \
      -exec cp {} "$out/include/c++/$version/" \;
  elif [ -d "$compiler/include/c++" ]; then
    cp -R "$compiler/include/c++" "$out/include/"
  fi
  if [ -d "$sysroot/include" ]; then
    cp -R "$sysroot/include" "$out/$target/"
  fi

  # Use one driver for gcc and g++. Bind external tools at install time.
  {
    printf '#!%s\ntarget=%q\nversion=%q\nsdk=%q\nld=%q\n' "$BASH" "$target" "$version" "$sdk" "$LD"
    cat "$driver_body"
  } > "$out/bin/gcc"
  chmod +x "$out/bin/gcc"
  ln -sf gcc "$out/bin/g++"

  cat > smoke.c <<'C'
int answer(void) { return VALUE; }
C
  cat > smoke.cc <<'CXX'
extern "C" int answer(void);
int main() { return answer() != 42; }
CXX
  for tool in gcc g++; do
    "$out/bin/$tool" -dumpversion > "$bootstrap_share/$tool-version.stdout"
    "$out/bin/$tool" -DVALUE=42 -E smoke.c > smoke.i
    grep -q 'return 42' smoke.i
    if "$out/bin/$tool" -E -include missing-bootstrap-header.h smoke.c > /dev/null 2> missing.log; then
      echo "$tool accepted a missing header" >&2
      exit 1
    fi
    grep -q missing-bootstrap-header.h missing.log
  done
  "$out/bin/gcc" -c -DVALUE=42 smoke.c -o smoke.o
  "$out/bin/g++" smoke.cc smoke.o -o "$bootstrap_share/smoke"
  "$bootstrap_share/smoke"
}

if [ "${GCC_MODERN_RESUME:-0}" != 1 ] || [ ! -f Makefile ]; then
  ../src/configure "${configure_flags[@]}" MAKEINFO=true \
    2>&1 | tee "$bootstrap_share/configure.log"
else
  printf 'Reusing existing %s configure state in %s\n' "$label" "$PWD" > "$bootstrap_share/configure.resume"
fi

make_tool=${BOOTSTRAP_MAKE:-"$make_in/bin/make"}
build_cores=${BOOTSTRAP_JOBS:-1}
make_dir=${GCC_MODERN_MAKE_DIR:-.}
make_targets=${GCC_MODERN_TARGETS:-all}

if [ -f Makefile ]; then
  cc_for_build_escaped="$(printf '%s\n' "$CC_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  cxx_for_build_escaped="$(printf '%s\n' "$CXX_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  cpp_for_build_escaped="$(printf '%s\n' "$CPP_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  cflags_escaped="$(printf '%s\n' "$CFLAGS" | sed 's/[\/&]/\\&/g')"
  cppflags_for_build_escaped="$(printf '%s\n' "${CPPFLAGS_FOR_BUILD:-}" | sed 's/[\/&]/\\&/g')"
  cflags_for_build_escaped="$(printf '%s\n' "$CFLAGS_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  cxxflags_for_build_escaped="$(printf '%s\n' "$CXXFLAGS_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  ldflags_for_build_escaped="$(printf '%s\n' "$LDFLAGS_FOR_BUILD" | sed 's/[\/&]/\\&/g')"
  while IFS= read -r makefile; do
    perl -0pi \
      -e "s@^CC_FOR_BUILD = .*\$@CC_FOR_BUILD = $cc_for_build_escaped@m;" \
      -e "s@^CXX_FOR_BUILD = .*\$@CXX_FOR_BUILD = $cxx_for_build_escaped@m;" \
      -e "s@^CPP_FOR_BUILD = .*\$@CPP_FOR_BUILD = $cpp_for_build_escaped@m;" \
      -e "s@^CFLAGS = .*\$@CFLAGS = $cflags_escaped@m;" \
      -e "s@^CPPFLAGS_FOR_BUILD = .*\$@CPPFLAGS_FOR_BUILD = $cppflags_for_build_escaped@m;" \
      -e "s@^CFLAGS_FOR_BUILD = .*\$@CFLAGS_FOR_BUILD = $cflags_for_build_escaped@m;" \
      -e "s@^CXXFLAGS_FOR_BUILD = .*\$@CXXFLAGS_FOR_BUILD = $cxxflags_for_build_escaped@m;" \
      -e "s@^LDFLAGS_FOR_BUILD = .*\$@LDFLAGS_FOR_BUILD = $ldflags_for_build_escaped@m;" \
      -e "s@^BUILD_LDFLAGS[[:space:]]*=.*\$@BUILD_LDFLAGS = $ldflags_for_build_escaped@m;" \
      "$makefile"
  done < <(find . -name Makefile -type f)
  # GCC 15 exports CPP_FOR_BUILD natively, but GCC 10's top-level
  # BUILD_EXPORTS predates that plumbing and otherwise leaks the target CPP
  # wrapper into build-machine sub-configures.  That wrapper cannot see the
  # staged libc headers, so configure-build-libiberty fails its preprocessor
  # sanity check even though CC_FOR_BUILD is correct.  Add the matching build
  # preprocessor only when the generated Makefile has no build CPP export.
  if ! grep -q 'CPP=.*export CPP' Makefile; then
    perl -0pi \
      -e "s@(\\tCC=\"\\\$\\(CC_FOR_BUILD\\)\"; export CC; \\\\\n)@\$1\\tCPP=\"$cpp_for_build_escaped\"; export CPP; \\\\\n@;" \
      Makefile
    grep -Fq "CPP=\"$CPP_FOR_BUILD\"; export CPP;" Makefile
  fi
  perl -0pi \
    -e "s@^(BUILD_EXPORTS = \\\\\n(?:.*?\\n)*?\tCFLAGS=\"\\\$\\(CFLAGS_FOR_BUILD\\)\"; export CFLAGS; \\\\\n)@\$1\tCPPFLAGS=\"\\\$\\(CPPFLAGS_FOR_BUILD\\)\"; export CPPFLAGS; \\\\\n@ms;" \
    -e "s@^(EXTRA_BUILD_FLAGS = \\\\\n\tCFLAGS=\"\\\$\\(CFLAGS_FOR_BUILD\\)\" \\\\\n)(\tLDFLAGS=)@\$1\tCXXFLAGS=\"\\\$\\(CXXFLAGS_FOR_BUILD\\)\" \\\\\n\$2@m;" \
    -e "s@^(EXTRA_BUILD_FLAGS = \\\\\n\tCFLAGS=\"\\\$\\(CFLAGS_FOR_BUILD\\)\" \\\\\n)(\tCXXFLAGS=)@\$1\tCPPFLAGS=\"\\\$\\(CPPFLAGS_FOR_BUILD\\)\" \\\\\n\$2@m;" \
    Makefile
  while IFS= read -r makefile; do
    perl -0pi \
      -e "s@^CC = .*\$@CC = $cc_for_build_escaped@m;" \
      -e "s@^CXX = .*\$@CXX = $cxx_for_build_escaped@m;" \
      -e "s@^CPPFLAGS = .*\$@CPPFLAGS = $cppflags_for_build_escaped@m;" \
      -e "s@^CFLAGS = .*\$@CFLAGS = $cflags_for_build_escaped@m;" \
      -e "s@^CXXFLAGS = .*\$@CXXFLAGS = $cxxflags_for_build_escaped@m;" \
      -e "s@^LDFLAGS = .*\$@LDFLAGS = $ldflags_for_build_escaped@m;" \
      "$makefile"
  done < <(find "./build-$target" -name Makefile -type f 2>/dev/null || true)
  find "./build-$target" -path '*/libcpp/Makefile' -type f -exec touch {} + 2>/dev/null || true
  target_arch="${target%%-*}"
  for build_archive_dir in "./build-$target/libcpp"; do
    if [ -f "$build_archive_dir/libcpp.a" ] \
      && command -v lipo >/dev/null 2>&1 \
      && ! lipo -info "$build_archive_dir/libcpp.a" 2>/dev/null | grep -q "architecture: $target_arch\\|are: .*\\b$target_arch\\b"; then
      rm -f "$build_archive_dir"/libcpp.a
      find "$build_archive_dir" -maxdepth 1 -name '*.o' -delete
      find "$build_archive_dir/.deps" -type f \( -name '*.TPo' -o -name '*.Po' \) -delete 2>/dev/null || true
    fi
    if [ -f "$build_archive_dir/libcpp.a" ] \
      && command -v nm >/dev/null 2>&1 \
      && nm "$build_archive_dir/libcpp.a" 2>/dev/null | grep -q 'cpp_finishP10cpp_readerPl'; then
      rm -f "$build_archive_dir"/libcpp.a
      find "$build_archive_dir" -maxdepth 1 -name '*.o' -delete
      find "$build_archive_dir/.deps" -type f \( -name '*.TPo' -o -name '*.Po' \) -delete 2>/dev/null || true
    fi
  done
  if [ -f libcody/libcody.a ] \
    && command -v nm >/dev/null 2>&1 \
    && nm libcody/libcody.a 2>/dev/null | grep -q 'Resolver10GetCMINameERKSs'; then
    rm -f libcody/libcody.a
    find libcody -maxdepth 1 -name '*.o' -delete
    find libcody -maxdepth 2 -path '*/.deps/*' -type f \( -name '*.TPo' -o -name '*.Po' \) -delete 2>/dev/null || true
  fi
  find . -path '*/mpfr/src/Makefile' -type f -exec perl -0pi \
    -e 's@^(DEFS = .*)$@$1 -DHAVE_WCHAR_H=1@m; s@[[:space:]]-Dwint_t=int@@g' \
    {} +
  if [ -d "build-$target" ] && [ ! -x "build-$target/fixincludes/fixinc.sh" ]; then
    mkdir -p "build-$target/fixincludes"
    cat > "build-$target/fixincludes/fixinc.sh" <<'FIXINC_SH'
#!/bin/sh
exit 0
FIXINC_SH
    chmod +x "build-$target/fixincludes/fixinc.sh"
  fi
  if [ -f gcc/auto-host.h ]; then
    perl -0pi \
      -e 's@^#define HAVE_DECL_STRSIGNAL 0$@#define HAVE_DECL_STRSIGNAL 1@m;' \
      -e 's@^#define HAVE_DECL_GETRLIMIT 0$@#define HAVE_DECL_GETRLIMIT 1@m;' \
      -e 's@^#define HAVE_DECL_SETRLIMIT 0$@#define HAVE_DECL_SETRLIMIT 1@m;' \
      -e 's@^#define HAVE_DECL_MADVISE 0$@#define HAVE_DECL_MADVISE 1@m;' \
      -e 's@^#define MKDIR_TAKES_ONE_ARG 1$@/* #undef MKDIR_TAKES_ONE_ARG */@m;' \
      -e 's@^#define rlim_t long$@/* #undef rlim_t */@m;' \
      -e 's@/\* Define to 1 if you have the <sys/locking\.h> header file\. \*/\n#ifndef USED_FOR_TARGET\n#define HAVE_SYS_LOCKING_H 1\n#endif@/* Define to 1 if you have the <sys/locking.h> header file. */\n/* #undef HAVE_SYS_LOCKING_H */@;' \
      gcc/auto-host.h
    if [ -f gcc/config.status ]; then
      perl -0pi \
        -e 's@D\["HAVE_DECL_STRSIGNAL"\]=" 0"@D["HAVE_DECL_STRSIGNAL"]=" 1"@m;' \
        -e 's@D\["HAVE_DECL_GETRLIMIT"\]=" 0"@D["HAVE_DECL_GETRLIMIT"]=" 1"@m;' \
        -e 's@D\["HAVE_DECL_SETRLIMIT"\]=" 0"@D["HAVE_DECL_SETRLIMIT"]=" 1"@m;' \
        -e 's@D\["HAVE_DECL_MADVISE"\]=" 0"@D["HAVE_DECL_MADVISE"]=" 1"@m;' \
        -e 's@D\["MKDIR_TAKES_ONE_ARG"\]=" 1"@D["MKDIR_TAKES_ONE_ARG"]=" /* undef */"@m;' \
        -e 's@D\["rlim_t"\]=" long"@D["rlim_t"]=" /* undef */"@m;' \
        gcc/config.status
    fi
    if [ -f gcc/config.cache ]; then
      perl -0pi \
        -e 's@^gcc_cv_have_decl_strsignal=.*$@gcc_cv_have_decl_strsignal=yes@m;' \
        -e 's@^gcc_cv_have_decl_getrlimit=.*$@gcc_cv_have_decl_getrlimit=yes@m;' \
        -e 's@^gcc_cv_have_decl_setrlimit=.*$@gcc_cv_have_decl_setrlimit=yes@m;' \
        -e 's@^gcc_cv_have_decl_madvise=.*$@gcc_cv_have_decl_madvise=yes@m;' \
        -e 's@^ac_cv_type_rlim_t=.*$@ac_cv_type_rlim_t=yes@m;' \
        -e 's@^ac_cv_header_direct_h=.*$@ac_cv_header_direct_h=\${ac_cv_header_direct_h=no}@m;' \
        -e 's@^ac_cv_header_malloc_h=.*$@ac_cv_header_malloc_h=\${ac_cv_header_malloc_h=no}@m;' \
        -e 's@^ac_cv_header_sys_auxv_h=.*$@ac_cv_header_sys_auxv_h=\${ac_cv_header_sys_auxv_h=no}@m;' \
        -e 's@^ac_cv_header_sys_locking_h=.*$@ac_cv_header_sys_locking_h=\${ac_cv_header_sys_locking_h=no}@m;' \
        -e 's@^ac_cv_header_thread_h=.*$@ac_cv_header_thread_h=\${ac_cv_header_thread_h=no}@m;' \
        gcc/config.cache
      grep -q '^gcc_cv_have_decl_strsignal=' gcc/config.cache || printf '%s\n' 'gcc_cv_have_decl_strsignal=yes' >> gcc/config.cache
      grep -q '^gcc_cv_have_decl_getrlimit=' gcc/config.cache || printf '%s\n' 'gcc_cv_have_decl_getrlimit=yes' >> gcc/config.cache
      grep -q '^gcc_cv_have_decl_setrlimit=' gcc/config.cache || printf '%s\n' 'gcc_cv_have_decl_setrlimit=yes' >> gcc/config.cache
      grep -q '^gcc_cv_have_decl_madvise=' gcc/config.cache || printf '%s\n' 'gcc_cv_have_decl_madvise=yes' >> gcc/config.cache
      grep -q '^ac_cv_type_rlim_t=' gcc/config.cache || printf '%s\n' 'ac_cv_type_rlim_t=yes' >> gcc/config.cache
      grep -q '^ac_cv_header_direct_h=' gcc/config.cache || printf '%s\n' 'ac_cv_header_direct_h=${ac_cv_header_direct_h=no}' >> gcc/config.cache
      grep -q '^ac_cv_header_malloc_h=' gcc/config.cache || printf '%s\n' 'ac_cv_header_malloc_h=${ac_cv_header_malloc_h=no}' >> gcc/config.cache
      grep -q '^ac_cv_header_sys_auxv_h=' gcc/config.cache || printf '%s\n' 'ac_cv_header_sys_auxv_h=${ac_cv_header_sys_auxv_h=no}' >> gcc/config.cache
      grep -q '^ac_cv_header_sys_locking_h=' gcc/config.cache || printf '%s\n' 'ac_cv_header_sys_locking_h=${ac_cv_header_sys_locking_h=no}' >> gcc/config.cache
      grep -q '^ac_cv_header_thread_h=' gcc/config.cache || printf '%s\n' 'ac_cv_header_thread_h=${ac_cv_header_thread_h=no}' >> gcc/config.cache
    fi
    echo timestamp > gcc/cstamp-h
    rm -f gcc/toplev.o gcc/opts.o gcc/gcc.o gcc/darwin-driver.o \
      gcc/.deps/toplev.TPo gcc/.deps/toplev.Po \
      gcc/.deps/opts.TPo gcc/.deps/opts.Po \
      gcc/.deps/gcc.TPo gcc/.deps/gcc.Po \
      gcc/.deps/darwin-driver.TPo gcc/.deps/darwin-driver.Po
  fi
  if [ -f gcc/Makefile ] && ! grep -q 'DARWIN_BOOTSTRAP_GCOV_STUB_RULES' gcc/Makefile; then
    cat >> gcc/Makefile <<'GCOV_STUB_RULES'

# DARWIN_BOOTSTRAP_GCOV_STUB_RULES
gcov$(exeext):
	@touch $@
gcov-dump$(exeext):
	@touch $@
gcov-tool$(exeext):
	@touch $@
GCOV_STUB_RULES
  fi
  if [ -f gcc/Makefile ]; then
    perl -0pi \
      -e 's@^STMP_FIXINC[[:space:]]*=.*$@STMP_FIXINC =@m;' \
      -e 's@^LIBBACKTRACE[[:space:]]*=.*$@LIBBACKTRACE = ../libbacktrace/.libs/libbacktrace.a@m;' \
      -e 's@^BACKTRACEINC[[:space:]]*=.*$@BACKTRACEINC = -I\$(BACKTRACE)@m;' \
      -e 's@s-macro_list : .*?\n\t\$\(STAMP\) s-macro_list@s-macro_list :\n\t: > macro_list\n\t\$\(STAMP\) s-macro_list@s;' \
      -e 's@s-fixinc_list : .*?\n\t\$\(STAMP\) s-fixinc_list@s-fixinc_list :\n\techo ";" > fixinc_list\n\t\$\(STAMP\) s-fixinc_list@s;' \
      -e 's@^selftest-c: s-selftest-c$@selftest-c:@m;' \
      -e 's@^selftest-c\+\+: s-selftest-c\+\+$@selftest-c++:@m;' \
      gcc/Makefile
    if ! grep -q 'DARWIN_BOOTSTRAP_GENMATCH_CPPLIB' gcc/Makefile; then
      cat >> gcc/Makefile <<'GENMATCH_CPPLIB_RULES'

# DARWIN_BOOTSTRAP_GENMATCH_CPPLIB
# Darwin ld resolves static archives left-to-right and does not rescan archive
# members for intra-archive C++ references.  Repeating libcpp at the end keeps
# the modern GCC build/genmatch link strict without falling back to host clang++.
build/genmatch$(build_exeext): BUILD_LIBS += $(BUILD_CPPLIB)
GENMATCH_CPPLIB_RULES
    fi
  fi
  mkdir -p libbacktrace/.libs
  cat > libbacktrace/darwin-bootstrap-backtrace-stub.c <<'BACKTRACE_STUB_C'
#include "backtrace.h"

struct backtrace_state {
  int unused;
};

static struct backtrace_state darwin_bootstrap_backtrace_state;

struct backtrace_state *
backtrace_create_state (const char *filename, int threaded,
                        backtrace_error_callback error_callback, void *data)
{
  (void) filename;
  (void) threaded;
  (void) error_callback;
  (void) data;
  return &darwin_bootstrap_backtrace_state;
}

int
backtrace_full (struct backtrace_state *state, int skip,
                backtrace_full_callback callback,
                backtrace_error_callback error_callback, void *data)
{
  (void) state;
  (void) skip;
  (void) callback;
  (void) error_callback;
  (void) data;
  return 0;
}

int
backtrace_simple (struct backtrace_state *state, int skip,
                  backtrace_simple_callback callback,
                  backtrace_error_callback error_callback, void *data)
{
  (void) state;
  (void) skip;
  (void) callback;
  (void) error_callback;
  (void) data;
  return 0;
}

void
backtrace_print (struct backtrace_state *state, int skip, FILE *file)
{
  (void) state;
  (void) skip;
  (void) file;
}

int
backtrace_pcinfo (struct backtrace_state *state, uintptr_t pc,
                  backtrace_full_callback callback,
                  backtrace_error_callback error_callback, void *data)
{
  (void) state;
  (void) pc;
  (void) callback;
  (void) error_callback;
  (void) data;
  return 0;
}

int
backtrace_syminfo (struct backtrace_state *state, uintptr_t addr,
                   backtrace_syminfo_callback callback,
                   backtrace_error_callback error_callback, void *data)
{
  (void) state;
  (void) addr;
  (void) callback;
  (void) error_callback;
  (void) data;
  return 0;
}
BACKTRACE_STUB_C
  "$CC" -O2 -g0 -DHAVE_STDINT_H=1 \
    -isystem "$sysroot/include" -I../src/libbacktrace \
    -c libbacktrace/darwin-bootstrap-backtrace-stub.c \
    -o libbacktrace/darwin-bootstrap-backtrace-stub.o
  "$AR" rc libbacktrace/.libs/libbacktrace.a libbacktrace/darwin-bootstrap-backtrace-stub.o
  "$RANLIB" libbacktrace/.libs/libbacktrace.a
  perl -0pi \
    -e 's@^(SUBDIRS = .*) fixincludes( .*)?$@$1$2@m;' \
    -e 's@^HOST_ISLLIBS = .*$@HOST_ISLLIBS =@m;' \
    -e 's@^HOST_ISLINC = .*$@HOST_ISLINC =@m;' \
    -e 's@^maybe-all-isl: all-isl$@maybe-all-isl:@m;' \
    -e 's@^maybe-configure-isl: configure-isl$@maybe-configure-isl:@m;' \
    -e 's@^maybe-install-isl: install-isl$@maybe-install-isl:@m;' \
    -e 's@^maybe-all-build-fixincludes: all-build-fixincludes$@maybe-all-build-fixincludes:@m;' \
    -e 's@^maybe-configure-build-fixincludes: configure-build-fixincludes$@maybe-configure-build-fixincludes:@m;' \
    -e 's@^maybe-all-fixincludes: all-fixincludes$@maybe-all-fixincludes:@m;' \
    -e 's@^maybe-configure-fixincludes: configure-fixincludes$@maybe-configure-fixincludes:@m;' \
    -e 's@^maybe-install-fixincludes: install-fixincludes$@maybe-install-fixincludes:@m;' \
    -e 's@^maybe-install-strip-fixincludes: install-strip-fixincludes$@maybe-install-strip-fixincludes:@m;' \
    Makefile
fi

if [ "$make_dir" = . ] && [ "$make_targets" = all-gcc ] && grep -q '^all-libcody:' Makefile; then
  make_targets="all-libcody all-gcc"
fi

## When GCC_MODERN_BUILD_TARGET_LIBS=1, also build libgcc +
## libstdc++ from the just-built xgcc, passing -isystem $sysroot/include
## via the same LIBGCC2_INCLUDES / CRTSTUFF_T_CFLAGS knobs that
## gcc-4.6/cxx.sh uses for the GCC 4.6 chain. Without these the target
## libgcc compile can't find <stdio.h> (the bundled $out/$target/include
## doesn't exist yet at build time).
target_lib_make_args=()
if [ "${GCC_MODERN_BUILD_TARGET_LIBS:-0}" = 1 ]; then
  ## GCC propagates CFLAGS_FOR_TARGET / CXXFLAGS_FOR_TARGET to recursive
  ## target builds; LIBGCC2_INCLUDES alone doesn't reach $target/libgcc
  ## from the top-level make. Pass the bootstrap sysroot includes via
  ## both so libgcc2.c can find <stdio.h> via tsystem.h.
  target_lib_make_args=(
    CFLAGS_FOR_TARGET="-O2 -g0 -isystem $sysroot/include"
    CXXFLAGS_FOR_TARGET="-O2 -g0 -isystem $sysroot/include"
    CRTSTUFF_T_CFLAGS="-isystem $sysroot/include"
    LIBGCC2_INCLUDES="-isystem $sysroot/include"
    ## libstdc++'s configure runs link tests with the build-tree xgcc;
    ## the staged sysroot has headers only, so the linker needs the real
    ## SDK for libSystem.
    LDFLAGS_FOR_TARGET="-Wl,-syslibroot,$sdk"
  )
fi

if [ "${GCC_MODERN_PACKAGE_ONLY:-0}" != 1 ]; then
  MAKEFLAGS= "$make_tool" -C "$make_dir" -j"$build_cores" \
    MAKEINFO=true \
    "${target_lib_make_args[@]}" \
    $make_targets \
    2>&1 | tee "$bootstrap_share/make.log"
  if [ "${GCC_MODERN_BUILD_TARGET_LIBS:-0}" = 1 ]; then
    ## include-fixed/limits.h includes its sibling syslimits.h; the gcc
    ## build stages only limits.h.  gsyslimits.h is the stock "no fixes
    ## needed" syslimits (include_next the system limits.h).  The header
    ## exists only after the all-gcc make, so the target libs run as a
    ## second make.
    if [ -f gcc/include-fixed/limits.h ] && [ ! -f gcc/include-fixed/syslimits.h ] \
       && [ -f ../src/gcc/gsyslimits.h ]; then
      cp ../src/gcc/gsyslimits.h gcc/include-fixed/syslimits.h
    fi
    MAKEFLAGS= "$make_tool" -C "$make_dir" -j"$build_cores" \
      MAKEINFO=true \
      "${target_lib_make_args[@]}" \
      all-target-libgcc \
      2>&1 | tee "$bootstrap_share/make-target-libgcc.log"
    ## gcc-10's darwin specs link -lemutls_w into every executable; the
    ## libstdc++ conftests need it in gcc/ or configure degrades to
    ## GCC_NO_EXECUTABLES.  Copy the built archive; create an empty one
    ## when the libgcc build doesn't produce it.
    if [ ! -f gcc/libemutls_w.a ]; then
      if [ -f "$target/libgcc/libemutls_w.a" ]; then
        cp "$target/libgcc/libemutls_w.a" gcc/libemutls_w.a
      else
        ## This libgcc configuration leaves libemutls_w.a out of
        ## EXTRA_PARTS; an archive holding one empty object satisfies
        ## the -lemutls_w in the driver specs (emutls itself lives in
        ## libgcc.a).
        : > emutls-stub.c
        ./gcc/xgcc -B./gcc/ -c emutls-stub.c -o emutls-stub.o
        "$cctools/bin/ar" rc gcc/libemutls_w.a emutls-stub.o
        "$cctools/bin/ranlib" gcc/libemutls_w.a || true
      fi
    fi
    ## Logged probe: the exact link the libstdc++ conftests run.  Shows
    ## the real linker error in the build log if configure would degrade
    ## to GCC_NO_EXECUTABLES.
    printf 'int main(void) { return 0; }\n' > target-link-probe.c
    echo "=== target link probe ==="
    ./gcc/xgcc -B./gcc/ -isystem "$sysroot/include" -Wl,-syslibroot,"$sdk" \
      target-link-probe.c -o target-link-probe || echo "=== target link probe FAILED ==="
    MAKEFLAGS= "$make_tool" -C "$make_dir" -j"$build_cores" \
      MAKEINFO=true \
      "${target_lib_make_args[@]}" \
      all-target-libstdc++-v3 \
      2>&1 | tee "$bootstrap_share/make-target-libstdcxx.log" || {
        config_log="$target/libstdc++-v3/config.log"
        if [ -f "$config_log" ]; then
          echo "=== $config_log: first failures ==="
          grep -n -B6 -A12 'cannot create executables\|^ld: \|error: ' "$config_log" | head -120
        fi
        exit 1
      }
  fi
else
  printf 'Skipped make for %s package-only handoff\n' "$label" > "$bootstrap_share/make.skipped"
fi

if [ "${GCC_MODERN_COMPILER_ONLY:-0}" = 1 ]; then
  package_modern_compiler
  printf 'Packaged compiler-only handoff for %s\n' "$label" > "$bootstrap_share/install.compiler-only"
  exit 0
fi

if [ "${GCC_MODERN_SKIP_INSTALL:-0}" != 1 ] && [ "$make_dir" = . ] && [ "$make_targets" = all ]; then
  MAKEFLAGS= "$make_tool" -j"$build_cores" install-strip \
    MAKEINFO=true \
    2>&1 | tee "$bootstrap_share/install.log"
else
  printf 'Skipped install for %s make_dir=%s targets=%s\n' "$label" "$make_dir" "$make_targets" > "$bootstrap_share/install.skipped"
  exit 0
fi

test -x "$out/bin/gcc"
test -x "$out/bin/g++"
"$out/bin/gcc" --version > "$bootstrap_share/gcc-version.stdout"
"$out/bin/g++" --version > "$bootstrap_share/g++-version.stdout"

cat > smoke.c <<'C'
int main(void) { return 42; }
C
"$out/bin/gcc" -S smoke.c -o "$bootstrap_share/smoke.s" \
  2>&1 | tee "$bootstrap_share/smoke.log"
test -s "$bootstrap_share/smoke.s"
