# Match the shell layout, including GCC's in-tree arithmetic libraries.
version: archives:
let
  host = import ./stage0/host-tools.nix;
in
derivation {
  name = "gcc-${version}-source";
  system = "x86_64-darwin";
  builder = "/bin/sh";
  __impureHostDeps = host.files ++ host.archives;
  args = [
    "-ec"
    ''
      export PATH=/usr/bin:/bin
      exec /bin/sh ${../scripts/unpack-gcc.sh} "$out" "$@"
    ''
    "unpack-gcc"
    version
  ]
  ++ archives;
}
