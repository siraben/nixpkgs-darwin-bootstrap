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
    )
    # ld64 computes the UUID before strip removes the debug map. Record
    # the sanitizer object files relative to the build directory.
    ++ lib.optional (name == "compiler-rt-libc") (
      lib.cmakeFeature "CMAKE_SHARED_LINKER_FLAGS" "-Wl,-oso_prefix,."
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
          # The final Intel LLD can also link Arm programs under Rosetta.
          # As in the seed, sign in memory before publishing the image.
          ++ lib.optional (name == "libllvm" && !firstBuild && !arm64) ../native/atomic-output.patch
          ++ lib.optional (name == "lld" && !arm64) ../native/sign-intel.patch
          # LLVM 23's resolver tests locate their YAML files via __FILE__.
          # Use LLVM's test input directory after remapping source paths.
          ++ lib.optional (
            name == "libllvm" && !firstBuild && lib.versionAtLeast old.version "23"
          ) ./orc-test-inputs.patch
          ++ lib.optional (name == "libclang" && !firstBuild) ./scan-build-wrappers.patch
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
      // lib.optionalAttrs (!firstBuild || builtins.elem name runtimes) {
        # The final compiler and its runtimes use __FILE__ for diagnostics.
        # Keep the source name without recording Nix's temporary directory.
        preConfigure = (old.preConfigure or "") + ''
          export NIX_CFLAGS_COMPILE="$NIX_CFLAGS_COMPILE -ffile-prefix-map=$NIX_BUILD_TOP=."
        '';
      }
      // lib.optionalAttrs (!firstBuild && name == "libllvm") {
        # The tests need llvm-config to find the build tree. Once they
        # pass, build the installed copy without those absolute paths.
        preInstall = (old.preInstall or "") + ''
          patch -d .. -p1 < ${./llvm-config-installed.patch}
          cmake --build . --target llvm-config
        '';
      }
      // lib.optionalAttrs (!firstBuild && name == "libclang") {
        # The analysis scripts find their modules and helper programs
        # relative to bin. Keep them together in Clang's Python output
        # before Nixpkgs splits the tools and removes libexec.
        postInstall = ''
          mkdir -p "$python"/{bin,lib,libexec,share}
          mv "$out"/bin/{analyze-build,intercept-build,scan-build-py,hmaptool,run-clang-tidy} "$python/bin"
          mv "$lib"/lib/{libear,libscanbuild} "$python/lib"
          mv "$lib"/libexec/{analyze-*,intercept-*} "$python/libexec"
          mv "$out/share/scan-view" "$python/share"
          patchShebangs "$python/libexec"
        ''
        # Follow the Arm pin and omit the separate Perl implementation.
        + lib.optionalString (!arm64) ''
          rm "$out/bin/scan-build" "$lib/libexec/ccc-analyzer" "$lib/libexec/c++-analyzer"
        ''
        + old.postInstall;
      }
    );
in
llvm.overrideScope (_: previous: lib.genAttrs projects (name: unpack name previous.${name}))
