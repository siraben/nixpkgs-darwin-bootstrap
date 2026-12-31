# shellcheck shell=bash
# Bootstrap the Arm build shell first. The payload gets a second Bash
# configured on the target, where the feature checks can run.
set -eu -o pipefail
: "${triple:?}" "${src:?}" "${out:?}" "${releases:?}" "${pipeSize:?}" "${version:?}" "${NIX_BUILD_CORES:?}"
gzip -dc "$src" | tar xf -
cd bash-5.3
for release in $releases "$pipeSize"; do
    patch --batch -p0 -s < "$release"
done

# Clang can compile the shipped parser, regex support and multibyte
# code. None of the first shell's TinyCC adaptations are needed.
export INSTALL
INSTALL=$(type -P install)
# The Xcode project check reads a process substitution. Use Darwin's
# open descriptors so the reader never has to wait for a named pipe.
export INTLBISON=: bash_cv_dev_fd=standard bash_cv_dev_stdin=absent
buildTriple=${buildTriple:-$triple}
"$BASH" ./configure --prefix="$out" \
    --build="$buildTriple" --host="$triple" \
    --without-bash-malloc --disable-command-timing \
    --disable-nls --disable-readline --disable-history --enable-job-control \
    --disable-progcomp --disable-bang-history --disable-restricted \
    --disable-net-redirections --disable-rpath --disable-threads \
    --disable-debugger --disable-help-builtin --disable-coprocesses \
    --disable-function-import
make -j"$NIX_BUILD_CORES" localedir= SHELL="$BASH" bash
mkdir -p "$out/bin"
cp bash "$out/bin/"
ln -s bash "$out/bin/sh"

llvm-otool -l "$out/bin/bash" > commands
grep -q LC_CODE_SIGNATURE commands
if [[ $buildTriple != "$triple" ]]; then
    # An Intel builder can produce this shell. Its first user runs on Arm.
    llvm-lipo "$out/bin/bash" -verify_arch arm64
    return
fi
"$out/bin/bash" --noprofile --norc -es -- "$version" "$triple" << 'EOF'
    [[ $MACHTYPE == "$2"* && $BASH_VERSION == "$1"\(* ]]
    set -o pipefail
    if (exit 3) | (exit 7) | true; then
        exit 1
    else
        [[ "$? ${PIPESTATUS[*]}" == "7 3 7 0" ]]
    fi
    [[ hello42 =~ ^hello([0-9]+)$ && ${BASH_REMATCH[1]} == 42 ]]
    readarray -t -d - parts < <(printf 'left-right')
    [[ ${parts[*]} == 'left right' ]]
EOF
