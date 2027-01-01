# Each LLVM component normally has a separate store copy of part of
# the release. Do that selection when unpacking the consumer instead.
# The same project can then be built twice from one checked archive.
{
  lib,
  ld64,
  llvm,
  firstBuild,
  arm64,
}:
let
  source = llvm.callPackage ({ monorepoSrc }: monorepoSrc) { };
  runtimes = [
    "compiler-rt-no-libc"
    "compiler-rt-libc"
  ];
  projects = [
    "libllvm"
    "libclang"
    "lld"
  ]
  ++ lib.optionals firstBuild runtimes;
  runtimePatches = [ ./compiler-rt-types.patch ] ++ lib.optional arm64 ../native/arm64-atomics.patch;

  # Both rebuilds are native. LLVM installs llvm-tblgen where Clang
  # and LLD look for it. Clang builds its own generators.
  # Drop the paths to the extra copies used for cross-compilation.
  isExternalGenerator =
    flag:
    lib.any (name: lib.hasPrefix "-D${name}:" flag) [
      "LLVM_TABLEGEN"
      "LLVM_TABLEGEN_EXE"
      "CLANG_TABLEGEN"
      "CLANG_TIDY_CONFUSABLE_CHARS_GEN"
    ];

  # The temporary compiler builds Darwin programs for the two hosts.
  # Wait until the second build for clangd, clang-tidy and the other
  # tools in clang-tools-extra.
  component =
    name: package:
    if firstBuild && name == "libclang" then
      package.override { enableClangToolsExtra = false; }
    else
      package;

  cmakeFlagsFor =
    name: flags:
    builtins.filter (flag: !isExternalGenerator flag) flags
    # The seed ld is a wrapper around ld64.lld. Ask the linker that
    # Clang will use for its version before compiling the driver.
    ++ lib.optional (firstBuild && name == "libclang") (
      lib.cmakeFeature "CMAKE_LINKER" "${ld64}/bin/ld"
    )
    ++ lib.optional (firstBuild && name == "libllvm") (
      lib.cmakeFeature "LLVM_TARGETS_TO_BUILD" "X86;AArch64"
    );

  # The Nixpkgs scripts choose the projects and place Polly under llvm/tools.
  # Preserve store timestamps for the SOURCE_DATE_EPOCH hook.
  copy = builtins.replaceStrings [ "cp -r " ] [ "cp -r --preserve=timestamps " ];
  unpack =
    name: package:
    (component name package).overrideAttrs (
      old:
      {
        src = source;
        cmakeFlags = cmakeFlagsFor name old.cmakeFlags;
        patches =
          (old.patches or [ ])
          ++ lib.optional (name == "libllvm") ../native/reexport-dylib.patch
          ++ lib.optionals (builtins.elem name runtimes) runtimePatches;
        unpackPhase = ''
          runHook preUnpack
          (
            out="$PWD/${source.name}"
            ${copy old.src.buildCommand}
          )
          chmod -R u+w -- "$sourceRoot"
          runHook postUnpack
        '';
      }
      // lib.optionalAttrs (builtins.elem name runtimes) {
        # Overflow checks and sanitizer reports use __FILE__. Keep the
        # source name without recording Nix's temporary build directory.
        preConfigure = old.preConfigure + ''
          export NIX_CFLAGS_COMPILE="$NIX_CFLAGS_COMPILE -ffile-prefix-map=$NIX_BUILD_TOP=."
        '';
      }
    );
in
llvm.overrideScope (_: previous: lib.genAttrs projects (name: unpack name previous.${name}))
