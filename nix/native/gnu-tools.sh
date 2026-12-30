# shellcheck shell=bash
# Assemble a native PATH before handing the first builder to Nix.
set -eu -o pipefail
: "${darwinArch:?}" "${inputs:?}" "${out:?}" "${llvm:?}"
mkdir -p "$out/bin"
for package in $inputs; do
    ln -s "$package"/bin/* "$out/bin/"
    for program in "$package"/bin/* "$package"/libexec/coreutils/libstdbuf.so; do
        if [[ ! -f $program || -L $program ]]; then continue; fi
        "$llvm/bin/llvm-lipo" "$program" -verify_arch "$darwinArch"
        "$llvm/bin/llvm-otool" -l "$program" > commands
        grep -q LC_CODE_SIGNATURE commands
    done
done

# GNU gzip and grep normally install these as small shell scripts.
alias_command() {
    cat > "$out/bin/$1" << EOF
#!$out/bin/bash
exec "$out/bin/$2" $3 "\$@"
EOF
    chmod +x "$out/bin/$1"
}
ln -s xz "$out/bin/lzma"
alias_command gunzip gzip -d
alias_command zcat gzip -dc
alias_command egrep grep -E
alias_command fgrep grep -F

# Build and unpack a tiny release using only the installed programs.
export PATH="$out/bin" SHELL="$out/bin/bash"
unset MAKE MAKEFLAGS CXX
cat > Makefile << 'EOF'
all:
	@echo '$(SHELL) $(CXX)'
EOF
make > defaults
printf 'sh c++\n' | cmp - defaults
mkdir example
printf '#!%s\necho 42\n' "$SHELL" > "example/run me"
chmod 751 "example/run me"
tar cf - example | gzip -n > release.tar.gz
mv example original
gunzip -c release.tar.gz | tar xf -
diff -r original example

# Darwin headers, Python and LLVM use these GNU options during bootstrap.
install -Dm644 -t headers "original/run me"
sed -E -i 's/(echo) 42/\1 43/' "headers/run me"
printf '#!%s\r\necho 43\r\n' "$SHELL" > expected
diff --strip-trailing-cr expected "headers/run me"
find example -type f -print0 | xargs -0 -n1 test -x
test "$("example/run me")" = 42
printf 'hello\n' | PATH='' "$out/bin/xargs" > actual
printf 'hello\n' | cmp - actual
