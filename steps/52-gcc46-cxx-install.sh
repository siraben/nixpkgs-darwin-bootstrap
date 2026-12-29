#!/bin/sh
# The same launcher selects GCC's C++ driver when called as g++.
set -eu
out="$TARGET/gcc46-cxx"
rm -rf "$out"
mkdir -p "$out/bin"
ln -s ../../gcc46-bootstrap/bin/gcc "$out/bin/g++"

# Check separate compilation and linking before the C++ library exists.
work="$TARGET/work/gcc46-cxx-install"
rm -rf "$work"
mkdir -p "$work"
cd "$work"
printf 'int helper(){ return 35; }\n' > a.cc
printf 'int helper(); int main(){ return helper() + 7; }\n' > b.cc
"$out/bin/g++" -c a.cc -o a.o
"$out/bin/g++" -c b.cc -o b.o
"$out/bin/g++" a.o b.o -o prog
status=0
./prog || status=$?
test "$status" -eq 42 || {
    echo "g++ smoke test failed: exit $status (want 42)" >&2; exit 1
}
echo "GCC 4.6 C++ program exited 42"
