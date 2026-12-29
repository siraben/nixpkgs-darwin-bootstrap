# Apple file operations and checks used by the shell recipes. The builder
# declares only the groups needed at that stage. Keep compilers, developer
# tools, additional interpreters and broad directory grants out of here.
{
  files = [
    "/bin/sh"
    "/bin/bash" # Darwin sh execs Bash in POSIX mode.
    "/usr/lib/libSystem.B.dylib"
    "/bin/cat"
    "/bin/chmod"
    "/bin/cp"
    "/bin/dd"
    "/bin/ln"
    "/bin/mkdir"
    "/bin/rm"
    "/usr/bin/cmp"
    "/usr/bin/grep"
    "/usr/bin/install"
    "/usr/bin/wc"
  ];
  archives = [
    "/bin/mv"
    "/usr/bin/bsdtar"
    "/usr/bin/openssl"
    "/usr/bin/tar"
    "/usr/bin/tail"
  ];
  mescc = [
    "/bin/mv"
    "/usr/bin/tr"
  ];
  driver = [
    "/bin/mv"
    "/usr/bin/basename"
    "/usr/bin/cksum"
    "/usr/bin/dirname"
    "/usr/bin/mktemp"
    "/usr/bin/readlink"
  ];
  objects = [
    "/usr/bin/od"
    "/usr/bin/tr"
  ];
}
