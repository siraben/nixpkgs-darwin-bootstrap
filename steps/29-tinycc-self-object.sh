#!/bin/sh
set -eu
exec /bin/sh "$ROOT/scripts/tinycc-generation.sh" self object
