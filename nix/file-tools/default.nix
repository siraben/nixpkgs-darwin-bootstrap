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
  __impureHostDeps = host.files ++ host.driver ++ host.archives;
  tools = text-tools;
  diffutils = archives."diffutils-2.7.tar.gz";
  gzip = archives."gzip-1.2.4.tar.gz";
  ustar = ./ustar.patch;
  pax = ./pax.patch;
  tar = archives."tar-1.12.tar.gz";
}
