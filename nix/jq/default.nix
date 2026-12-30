# Bootstrap the jq command used on the SDK's JSON stubs. The stage 1
# library has no threads. Keep jq's binary64 and non-Oniguruma paths.
{ stage1 }:
stage1.stdenv.mkDerivation {
  pname = "darwin-seed-jq";
  version = "1.8.2";
  src = (import ../archives.nix)."jq-1.8.2.tar.gz";
  allowedReferences = [ ];
  buildCommand = ''
    set -o pipefail
    gzip -dc "$src" | tar xf -
    cd "jq-$version"
    cp ${./seed.h} seed.h
    cp ${./seed.c} seed.c
    cp ${../libgen/libgen.h} libgen.h
    cp ${../libgen/dirname.c} dirname.c

    # Initialize the per-process hash seed once in the only thread.
    sed -i -e '/^#include <pthread.h>/d' \
        -e 's/^static pthread_once_t hash_seed_once = PTHREAD_ONCE_INIT;/static int hash_seed_ready;/' \
        -e 's/pthread_once(&hash_seed_once, jvp_hash_seed_init);/if (!hash_seed_ready) { jvp_hash_seed_init(); hash_seed_ready = 1; }/' src/jv.c
    # The seed's time zone is fixed at UTC.
    sed -i '/^ *tzset();/d' src/util.c

    # The release includes generated parser and lexer sources. Like
    # Makefile.am, embed the jq standard library as a byte array.
    od -v -A n -t u1 -- src/builtin.jq |
        awk '{ for (i = 1; i <= NF; i++) printf "%d,", $i; print "" }' > src/builtin.inc
    echo '#define JQ_CONFIG "--disable-decnum --with-oniguruma=no"' > src/config_opts.inc
    mkdir -p "$out/bin"
    "$CC" -I. -Isrc -include seed.h \
        src/{builtin,bytecode,compile,execute,jq_test,jv,jv_alloc,jv_aux}.c \
        src/{jv_dtoa,jv_file,jv_parse,jv_print,jv_unicode,linker,locfile}.c \
        src/{util,lexer,parser,main}.c seed.c dirname.c -o "$out/bin/jq"

    # Match the selection and update operators used by process-stubs.nix.
    # shellcheck disable=SC2016 # jq binds $libs via --argjson.
    printf '%s\n' '{"names":["drop","keep"]}' |
        "$out/bin/jq" -c --argjson libs '["drop"]' \
            '.names[] |= select([.] | inside($libs) | not)' > actual
    printf '%s\n' '{"names":["keep"]}' > expected
    cmp expected actual
  '';
}
