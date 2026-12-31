{
  system,
  text-tools,
  byacc,
  coreutils,
}:
let
  host = import ../stage0/host-tools.nix;
  archives = import ../archives.nix;
in
derivation {
  name = "darwin-stage0-file-tools";
  inherit system byacc coreutils;
  builder = "/bin/sh";
  args = [ ./build.sh ];
  # Coreutils supplies file operations. The compiler driver still needs
  # mktemp. Apple's tar unpacks the sources of its own replacement.
  __impureHostDeps = host.shell ++ [
    "/usr/bin/mktemp"
    "/usr/bin/bsdtar"
    "/usr/bin/tar"
  ];
  tools = text-tools;
  diffutils = archives."diffutils-2.7.tar.gz";
  gzip = archives."gzip-1.2.4.tar.gz";
  ustar = ./ustar.patch;
  pax = ./pax.patch;
  groupLookup = ./group.patch;
  tar = archives."tar-1.12.tar.gz";
}
