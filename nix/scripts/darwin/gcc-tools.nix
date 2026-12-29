# Switch to Mach-O at libgcc. Keep Make and both front ends from the
# standalone chain. Use the signed Nixpkgs tools to assemble and link.
{ bootstrap-gnumake, darwinBuildTools, ... }:
''
  ${darwinBuildTools.setup}
  cctools=${darwinBuildTools.tools}/cctools
  export PATH="${bootstrap-gnumake}/bin:$cctools:$PATH"
  export MAKE=${bootstrap-gnumake}/bin/make
  export BOOTSTRAP_MAKE="$MAKE"
''
