#!/bin/sh
# Run in a private build directory with the absolute path to Kaem.
# An empty first PATH entry exercises open(2) failure. An external command
# exercises fork, execve and waitpid. A builtin alone cannot test them.
set -eu
mkdir -p kaem-test/empty kaem-test/bin
cd kaem-test
ln -sf "$1" bin/kaem-child
printf 'kaem-child -f child.kaem\n' > parent.kaem
printf 'echo child-ok\n' > child.kaem
search="$PWD/empty:$PWD/bin"
output=$(PATH="$search" "$1" -f parent.kaem)
test "$output" = child-ok

printf 'missing-command\n' > child.kaem
if PATH="$search" "$1" -f parent.kaem 2> error.log; then
    echo "kaem ignored a failing child" >&2
    exit 1
fi
grep -q 'missing-command NOT FOUND' error.log
grep -q 'Subprocess error 1' error.log
