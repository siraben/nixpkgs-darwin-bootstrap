#!/bin/sh
# Build the regular Mes libc and record its source mapping and object order.
set -eu
exec /bin/sh "$ROOT/scripts/mescc-libc-step.sh" libc
