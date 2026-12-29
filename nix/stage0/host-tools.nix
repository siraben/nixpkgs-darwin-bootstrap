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
    "/bin/mv"
    "/bin/rm"
    "/usr/bin/cmp"
    "/usr/bin/grep"
    "/usr/bin/install"
    "/usr/bin/wc"
  ];
  archives = [
    "/usr/bin/bsdtar"
    "/usr/bin/openssl"
    "/usr/bin/tar"
    "/usr/bin/tail"
  ];
  mescc = [
    "/usr/bin/tr"
  ];
  driver = [
    "/usr/bin/basename"
    "/usr/bin/cksum"
    "/usr/bin/dirname"
    "/usr/bin/mktemp"
    "/usr/bin/readlink"
  ];
  coreutils = [ "/usr/bin/stat" ];
  objects = [
    "/usr/bin/od"
    "/usr/bin/tr"
  ];
  # These host utilities participate in GNU configure and generation of
  # makefiles and tables. Keep them out of the earlier compiler stages.
  configure = [
    "/bin/date"
    "/bin/echo"
    "/bin/expr"
    "/bin/hostname"
    "/bin/ls"
    "/bin/pwd"
    "/bin/rmdir"
    "/bin/sleep"
    "/bin/test"
    "/usr/bin/awk"
    "/usr/bin/comm"
    "/usr/bin/cut"
    "/usr/bin/diff"
    "/usr/bin/egrep"
    "/usr/bin/env"
    "/usr/bin/fgrep"
    "/usr/bin/find"
    "/usr/bin/head"
    "/usr/bin/printf"
    "/usr/bin/sed"
    "/usr/bin/sort"
    "/usr/bin/tail"
    "/usr/bin/touch"
    "/usr/bin/true"
    "/usr/bin/uname"
    "/usr/bin/uniq"
    "/usr/bin/xargs"
  ];
}
