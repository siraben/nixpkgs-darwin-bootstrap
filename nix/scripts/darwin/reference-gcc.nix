# Only the independent Hello reference uses this compiler. Preserve the
# Nixpkgs compiler and linker wrappers, including their flags and SDK.
# Run signed copies of the programs they launch on every configure probe.
{
  darwin,
  darwinBuildTools,
  gcc_latest,
  gnumake,
  runCommand,
  stdenv,
}:
let
  gcc = gcc_latest.cc;
  ld = darwin.binutils-unwrapped;
  inherit (darwinBuildTools) tools target;
in
runCommand "darwin-hello-reference-tools"
  {
    __impureHostDeps = import ./orchestration-host-deps.nix;
  }
  ''
    ${darwinBuildTools.setup}
    source ${./sign-copy.sh}
    mkdir -p "$out/bin" "$out/libexec"

    prepare_signed_build_tool bin/make ${gnumake}/bin/make
    prepare_signed_build_tool libexec/gcc ${gcc}/bin/gcc
    for program in cc1 collect2; do
      prepare_signed_build_tool "libexec/$program" ${gcc}/libexec/gcc/*/*/"$program"
    done
    ln -s ${target}/bin/as "$out/libexec/as"

    # Keep the original argv[0] for GCC's relative library search.
    substitute ${gcc_latest}/bin/gcc "$out/bin/gcc" \
      --replace-fail ${stdenv.shell} ${tools}/bin/bash \
      --replace-fail 'exec ${gcc}/bin/gcc' "exec -a ${gcc}/bin/gcc $out/libexec/gcc"
    substitute ${gcc_latest.bintools}/bin/ld "$out/libexec/ld" \
      --replace-fail ${stdenv.shell} ${tools}/bin/bash \
      --replace-fail ${ld}/bin/ld ${target}/bin/ld
    chmod +x "$out/bin/gcc" "$out/libexec/ld"
  ''
