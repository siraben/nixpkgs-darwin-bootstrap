# shellcheck shell=bash
# Nix starts the first aarch64 builder directly. Give it an arm64 Bash
# before handing the rest of the tools to Nixpkgs.
set -eu -o pipefail
: "${src:?}" "${out:?}" "${releases:?}" "${version:?}" "${NIX_BUILD_CORES:?}"
gzip -dc "$src" | tar xf -
cd bash-5.3
for release in $releases; do
    patch --batch -p0 -s < "$release"
done

# Clang can compile the shipped parser, regex support and multibyte
# code. None of the first shell's TinyCC adaptations are needed.
export INSTALL
INSTALL=$(type -P install)
export INTLBISON=: bash_cv_dev_fd=absent bash_cv_dev_stdin=absent
"$BASH" ./configure --prefix="$out" \
    --build=aarch64-apple-darwin --host=aarch64-apple-darwin \
    --without-bash-malloc --disable-command-timing \
    --disable-nls --disable-readline --disable-history --enable-job-control \
    --disable-progcomp --disable-bang-history --disable-restricted \
    --disable-net-redirections --disable-rpath --disable-threads \
    --disable-debugger --disable-help-builtin --disable-coprocesses \
    --disable-function-import
make -j"$NIX_BUILD_CORES" SHELL="$BASH" bash
mkdir -p "$out/bin"
cp bash "$out/bin/"
ln -s bash "$out/bin/sh"

llvm-otool -l "$out/bin/bash" > commands
grep -q LC_CODE_SIGNATURE commands
"$out/bin/bash" --noprofile --norc -es -- "$version" << 'EOF'
    [[ $MACHTYPE == aarch64-apple-darwin* && $BASH_VERSION == "$1"\(* ]]
    set -o pipefail
    if (exit 3) | (exit 7) | true; then
        exit 1
    else
        [[ "$? ${PIPESTATUS[*]}" == "7 3 7 0" ]]
    fi
    [[ hello42 =~ ^hello([0-9]+)$ && ${BASH_REMATCH[1]} == 42 ]]
EOF
