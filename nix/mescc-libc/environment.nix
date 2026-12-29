# Keep the bootstrapped interpreter, compiler and tools together.
{
  mesNyacc,
  mes-source,
  mes-m2,
  m1,
  hex2,
  m1-split,
  ...
}:
{
  MESCC_OBJECTS = ../../scripts/mescc-objects.sh;
  MES_PREFIX = mes-source;
  GUILE_LOAD_PATH = "${mes-source}/module:${mes-source}/mes/module:${mesNyacc}/module";
  MES = "${mes-m2}/bin/mes-m2";
  MESCC = "${mes-m2}/bin/mescc.scm";
  M1 = "${m1}/bin/M1";
  HEX2 = "${hex2}/bin/hex2";
  M1_SPLIT = "${m1-split}/bin/m1-split";
}
