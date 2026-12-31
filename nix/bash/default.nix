{
  system,
  text-tools,
  byacc,
  coreutils,
  file-tools,
}:
let
  host = import ../stage0/host-tools.nix;
  archives = import ../archives.nix;
  # Three-digit patch numbers sort in application order.
  releases = builtins.filter (file: builtins.match "bash53-[0-9]{3}" file != null) (
    builtins.attrNames archives
  );
in
derivation {
  name = "darwin-stage0-bash";
  inherit system byacc coreutils;
  builder = "/bin/sh";
  args = [ ./build.sh ];
  __impureHostDeps = host.shell ++ [
    "/usr/bin/mktemp"
    "/usr/bin/uname"
  ];
  files = file-tools;
  tools = text-tools;
  src = archives."bash-5.3.tar.gz";
  releases = map (file: archives.${file}) releases;
  converter = ./context.awk;
  pipeSize = ./pipe-size.patch;
  grammar = ./byacc.patch;
  jobControl = ./job-control.c;
  compat = ./bootstrap.patch;
  ranlib = ../../scripts/boot-ranlib;
}
