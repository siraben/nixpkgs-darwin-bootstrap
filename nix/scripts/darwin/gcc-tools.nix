# Keep the seed-built Make and text tools after switching to Mach-O.
# Nixpkgs still supplies the shell, assembler, linker and SDK.
{
  bootstrap-gnumake,
  bootstrap-text-tools,
  darwinBuildTools,
  ...
}:
''
  ${darwinBuildTools.setup}
  cctools=${darwinBuildTools.tools}/cctools
  export PATH="${bootstrap-gnumake}/bin:${bootstrap-text-tools}/bin:$cctools:$PATH"
  export MAKE=${bootstrap-gnumake}/bin/make
  export BOOTSTRAP_MAKE="$MAKE"
''
