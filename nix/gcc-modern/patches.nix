# Each release depends only on its own edits and the shared prerequisites.
{ version, label }:
let
  prefix = "gcc-${version}-";
in
builtins.path {
  path = ../patches/gcc-modern;
  name = "gcc-${version}-patches";
  filter =
    path: type:
    type == "directory"
    || builtins.substring 0 (builtins.stringLength prefix) (baseNameOf path) == prefix
    || baseNameOf path == "prerequisites.patch"
    || (label == "gcc10" && baseNameOf path == "darwin-unwind.patch");
}
