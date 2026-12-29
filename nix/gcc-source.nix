{
  gccModernGmpTarball,
  gccModernMpfrTarball,
  gccModernMpcTarball,
  gccModernIslTarball,
  runCommand,
  ...
}:
{ version, tarball }:
runCommand "gcc-${version}-source" { } ''
  sh ${../scripts/unpack-gcc.sh} "$out" "${version}" \
    ${tarball} ${gccModernGmpTarball} ${gccModernMpfrTarball} \
    ${gccModernMpcTarball} ${gccModernIslTarball}
''
