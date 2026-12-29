#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: nix/scripts/impure/build-gcc-phase.sh phase44|phase45|phase46

Runs the GCC bootstrap phase in a persistent local work directory so failures can
be reproduced and fixed without replaying a full Nix derivation each time.

Environment overrides:
  IMPURE_ROOT     Local work root, default: $PWD/work/impure
  BOOTSTRAP_MAKE  Make executable, defaults to bootstrap-gnumake
  BOOTSTRAP_JOBS  Parallel jobs, default: 2
  GCC46_CXX_RESUME  If 1, reuse existing phase44 build/gcc Makefiles
  GCC46_CXX_MAKE_DIR Make subdirectory for phase44 target iteration, e.g. gcc
  GCC46_CXX_TARGETS Make targets for phase44, e.g. "c-lang.o c-family/stub-objc.o"
  GCC46_CXX_SKIP_INSTALL If 1, stop after phase44 make targets
  TCC_OUT         phase34 tinycc Darwin cc store path
  ALL_GCC_OUT         phase35 GCC 4.6 all-gcc store path
  GCC46_OUT         phase37 GCC 4.6 bootstrap store path
  MAKE_OUT         phase39 GNU make store path
  GCC10_SRC_OUT         phase42 GCC 10 source store path
  GCC_LATEST_SRC_OUT         phase43 latest GCC source store path
  GCC46_CXX_OUT     local phase44 output path
  GCC10_OUT     local phase45 output path
  CCTOOLS         cctools store path
  BOOTSTRAP_SYSTEM flake package system, default: x86_64-darwin
EOF
}

if [ "$#" -ne 1 ]; then
  usage
  exit 2
fi

phase=$1
nix_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
flake_root=$(cd "$nix_root/.." && pwd)
impure_root=${IMPURE_ROOT:-"$flake_root/work/impure"}

system=${BOOTSTRAP_SYSTEM:-x86_64-darwin}
attr_path() {
  nix build --no-link --print-out-paths "$flake_root#packages.$system.$1"
}

nixpkgs_path() {
  local attr=$1
  nix eval --raw --impure --expr \
    "let flake = builtins.getFlake (toString $flake_root); pkgs = import flake.inputs.nixpkgs { system = \"$system\"; }; in pkgs.$attr.outPath"
}

phase34=${TCC_OUT:-}
phase35=${ALL_GCC_OUT:-}
phase37=${GCC46_OUT:-}
phase39=${MAKE_OUT:-}
phase42=${GCC10_SRC_OUT:-}
phase43=${GCC_LATEST_SRC_OUT:-}
cctools=${CCTOOLS:-}

mkdir -p "$impure_root"

case "$phase" in
  phase44|phase45|phase46) ;;
  -h|--help) usage; exit 0 ;;
  *) usage; exit 2 ;;
esac
if [ -z "$phase39" ]; then phase39=$(attr_path bootstrap-gnumake); fi
if [ -z "$cctools" ]; then cctools=$(nixpkgs_path cctools); fi
export BOOTSTRAP_MAKE=${BOOTSTRAP_MAKE:-"$phase39/bin/make"}
export BOOTSTRAP_JOBS=${BOOTSTRAP_JOBS:-2}
export BOOT_PATCH=${BOOT_PATCH:-"$(attr_path boot-patch)/bin/boot-patch"}
binutils=$(nixpkgs_path darwin.binutils-unwrapped)
export SDKROOT=${SDKROOT:-"$(nixpkgs_path apple-sdk)/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"}

if [ "$phase" = phase44 ]; then
  export GCC46_SIGN_TOOLS="$flake_root/scripts/sign-bootstrap-tools.sh"
  export GCC46_CXX_MPC_PATCH="$nix_root/patches/gcc-4.6.4-mpc-assume-mpfr.patch"
  export GCC46_BOOTSTRAP_OBJECT_FORMAT=macho
  export GCC46_BOOTSTRAP_AS="$binutils/bin/as"
  export GCC46_BOOTSTRAP_LD="$binutils/bin/ld"
  export GCC46_BOOTSTRAP_MACHO_CC="$(nixpkgs_path stdenv.cc.cc)/bin/clang"
  export GCC46_CXX_SDK_PATH="$SDKROOT"
  export GCC46_CXX_CSU_LIB="$(nixpkgs_path darwin.Csu)/lib"
  export GCC46_CXX_REBUILD_MACHO_PREREQS=1
else
  export GCC_MODERN_SDK_PATH="$SDKROOT"
  export GCC_MODERN_AS="$binutils/bin/as"
  export GCC_MODERN_LD="$binutils/bin/ld"
  export GCC_MODERN_PREPARED_SYSROOT="$nix_root/bootstrap/headers/gcc-modern-sysroot"
  export GCC_MODERN_SOURCE_PATCHES="$nix_root/patches/gcc-modern"
  export GCC_MODERN_BUILD_TARGET_LIBS=1
  export GCC_MODERN_TARGETS=${GCC_MODERN_TARGETS:-all-gcc}
  export GCC_MODERN_COMPILER_ONLY=${GCC_MODERN_COMPILER_ONLY:-1}
fi

case "$phase" in
  phase44)
    if [ -z "$phase34" ]; then phase34=$(attr_path tinycc-darwin-cc); fi
    if [ -z "$phase35" ]; then phase35=$(attr_path gcc46-all-gcc); fi
    if [ -z "$phase37" ]; then phase37=$(attr_path gcc46); fi
    work_dir="$impure_root/phase44-gcc46-cxx"
    out=${GCC46_CXX_OUT:-"$work_dir/out"}
    mkdir -p "$work_dir"
    cd "$work_dir"
    "$nix_root/scripts/gcc-4.6/cxx.sh" \
      "$phase35" \
      "$phase37" \
      "$phase34" \
      "$cctools/bin" \
      "$out" \
      4.6.4
    ;;
  phase45)
    if [ -z "$phase42" ]; then phase42=$(attr_path gcc10-source); fi
    phase44_out=${GCC46_CXX_OUT:-"$impure_root/phase44-gcc46-cxx/out"}
    work_dir="$impure_root/phase45-gcc10"
    out=${GCC10_OUT:-"$work_dir/out"}
    mkdir -p "$work_dir"
    cd "$work_dir"
    "$nix_root/scripts/gcc-modern/bootstrap-gcc.sh" \
      "$phase42" \
      "$phase44_out" \
      "$nix_root/scripts/gcc-modern/driver.sh" \
      "$cctools/bin" \
      "$out" \
      10.5.0 \
      gcc10
    ;;
  phase46)
    export ac_cv_func_posix_spawn=no ac_cv_func_posix_spawnp=no
    if [ -z "$phase43" ]; then phase43=$(attr_path gcc-latest-source); fi
    phase45_out=${GCC10_OUT:-"$impure_root/phase45-gcc10/out"}
    work_dir="$impure_root/phase46-gcc-latest"
    out=${GCC_LATEST_OUT:-"$work_dir/out"}
    mkdir -p "$work_dir"
    cd "$work_dir"
    "$nix_root/scripts/gcc-modern/bootstrap-gcc.sh" \
      "$phase43" \
      "$phase45_out" \
      "$nix_root/scripts/gcc-modern/driver.sh" \
      "$cctools/bin" \
      "$out" \
      "${GCC_LATEST_VERSION:-16.2.0}" \
      gcc-latest
    ;;
esac
