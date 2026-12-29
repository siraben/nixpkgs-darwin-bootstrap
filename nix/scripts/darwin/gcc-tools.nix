# Use the verified copies retained by the GCC 4.6 producer. In
# particular, $tools/make is the Make built by TinyCC.
gcc46-all-gcc:
''
  tools=${gcc46-all-gcc}/share/darwin-bootstrap/signed-build-tools
  export DARWIN_SIGNED_BUILD_TOOLS="$tools"
  export PATH="$tools:$tools/cctools:$PATH"
  export CONFIG_SHELL="$tools/bash" SHELL="$tools/bash"
  export CODESIGN_ALLOCATE="$tools/cctools/codesign_allocate"
  export BOOTSTRAP_MAKE="$tools/make"
''
