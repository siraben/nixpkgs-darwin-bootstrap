# Exact Apple-signed file/signature tools used by GCC wrapper orchestration.
# No compiler, assembler, linker, source-transform tool or user-data directory
# is admitted here. Store-pinned translation tools retain their existing inputs.
# Builders declare these via __impureHostDeps; the caller must explicitly permit
# the same paths in allowed-impure-host-deps when running a strict sandbox.
[
  "/bin/cp"
  "/bin/chmod"
  "/bin/mkdir"
  "/bin/rm"
  "/bin/ln"
  "/usr/bin/readlink"
  "/usr/bin/mktemp"
  "/usr/bin/codesign"
]
