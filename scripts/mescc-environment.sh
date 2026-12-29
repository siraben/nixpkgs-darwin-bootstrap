# shellcheck shell=sh
# Paths supplied to MesCC by the standalone builders.
export MES_PREFIX="$TARGET/mes-source"
export GUILE_LOAD_PATH="$MES_PREFIX/module:$MES_PREFIX/mes/module:$TARGET/nyacc/module"
export MES="$TARGET/bin/mes-m2" MESCC="$TARGET/share/mescc-trivial/mescc.scm"
export M1="$TARGET/bin/M1" HEX2="$TARGET/bin/hex2" M1_SPLIT="$TARGET/bin/m1-split"
export MESCC_OBJECTS="$ROOT/scripts/mescc-objects.sh"
