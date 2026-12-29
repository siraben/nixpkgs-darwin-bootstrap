# shellcheck shell=sh
# Paths supplied to MesCC by the standalone builders.
export MES_PREFIX="$TARGET/mes-source"
export GUILE_LOAD_PATH="$MES_PREFIX/module:$MES_PREFIX/mes/module:$TARGET/nyacc/module"
export MES="$TARGET/bin/mes-m2" MESCC="$TARGET/share/mescc-trivial/mescc.scm"
export M1="$TARGET/bin/M1" HEX2="$TARGET/bin/hex2" M1_SPLIT="$TARGET/bin/m1-split"
export MES_STACK=60000 MES_ARENA=60000000
export srcdest="$MES_PREFIX/" includedir="$MES_PREFIX/include" libdir="$MES_PREFIX/lib"
export MESCC_OBJECTS="$ROOT/scripts/mescc-objects.sh"

# A busy interpreter occupies about 1 GiB. Nix uses zero for all cores.
mescc_jobs=${BOOT_MESCC_JOBS:-${NIX_BUILD_CORES:-2}}
case "$mescc_jobs" in
    1 | 2 | 3 | 4) ;;
    '' | *[!0-9]*)
        echo "invalid MesCC parallelism: $mescc_jobs" >&2
        exit 2
        ;;
    *) mescc_jobs=4 ;;
esac

# Wait for the whole batch on failure as well. Nothing may still be
# writing objects when the caller joins them or the next build starts.
mescc_parallel() (
    compile_one=$1
    shift
    while [ "$#" -gt 0 ]; do
        count=0
        pids=
        while [ "$#" -gt 0 ] && [ "$count" -lt "$mescc_jobs" ]; do
            "$compile_one" "$1" &
            pids="$pids $!"
            shift
            count=$((count + 1))
        done
        status=0
        for pid in $pids; do
            wait "$pid" || status=1
        done
        if [ "$status" -ne 0 ]; then exit 1; fi
    done
)
