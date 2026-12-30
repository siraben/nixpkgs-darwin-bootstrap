# The SDK ships a TAPI v4 stream with one document per library.
# Match Nixpkgs' process-stubs.nix without translating through TAPI v5.
BEGIN {
    library = "'/usr/lib/system/libcorecrypto.dylib'"
}

function emit() {
    if (!skip) printf "%s", text
    text = ""
    skip = 0
}

# The affected re-export list has two names per line. Carry one name
# forward until the closing bracket to preserve the original wrapping.
$1 == library "," {
    indent = substr($0, 1, index($0, $1) - 1)
    pending = $2
    references++
    next
}

pending != "" {
    if (NF != 2 || index($1, "'/usr/lib/system/") != 1) exit 1
    text = text indent pending " " $1 " "
    if ($2 == "]") {
        text = text "]"
        pending = ""
    } else {
        pending = $2
    }
    text = text "\n"
    next
}

/^--- !tapi-tbd$/ {
    emit()
    documents++
}

/^tbd-version:/ && $2 == 4 { versions++ }

/^install-name:/ && $2 == library {
    skip = 1
    removed++
}

{ text = text $0 "\n" }

END {
    if (versions != documents || removed != 1 || references != 1 || pending != "") {
        print "unexpected libSystem stub layout" > "/dev/stderr"
        exit 1
    }
    emit()
}
