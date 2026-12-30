# replaceVarsWith leaves @name@ in place when its value is null. The
# caller passes the file first, then the names allowed to remain.
BEGIN {
    FS = "@"
    for (i = 2; i < ARGC; i++) allowed[ARGV[i]] = 1
    ARGC = 2
}

{
    # Check both sides of a shared delimiter in @out@next@.
    for (i = 2; i < NF; i++) {
        if ($i !~ /^[A-Za-z_][A-Za-z0-9_'-]*$/ || ($i in allowed)) continue
        print FILENAME ":" FNR ": unsubstituted @" $i "@"
        failed = 1
    }
}

END { if (failed) exit 1 }
