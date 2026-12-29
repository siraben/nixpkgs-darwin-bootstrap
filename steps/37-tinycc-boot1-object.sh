#!/bin/sh
set -eu
exec /bin/sh "$ROOT/scripts/tinycc-generation.sh" boot1 object
