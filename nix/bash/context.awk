# Bash ships context diffs. Feed boot-patch the same before and after
# lines in unified format, including the context in each replacement.
function emit() {
    if (!side) return
    side = 0

    # An insertion omits the old block. A deletion omits the new one.
    if (!before) { before = context; old = minus }
    if (!after)  { after = context; new = plus }
    if (before != old_count || after != new_count) {
        print "incomplete hunk in " FILENAME > "/dev/stderr"
        exit 1
    }
    printf "@@ -%d,%d +%d,%d @@\n", old_first, before, new_first, after
    printf "%s%s", old, new
    before = after = context = 0
    old = new = minus = plus = ""
}

/^--- [[:alpha:]]/ {
    emit()
    print "--- " $2
    print "+++ " $2
    next
}
/^\*\*\* [0-9]+,[0-9]+ \*\*\*\*$/ {
    emit()
    split($2, range, ",")
    old_first = range[1]
    old_count = range[2] - old_first + 1
    side = 1
    next
}
/^--- [0-9]+,[0-9]+ ----$/ {
    split($2, range, ",")
    new_first = range[1]
    new_count = range[2] - new_first + 1
    side = 2
    next
}

# Patch 15 omits the spaces on a blank context line.
side && (/^[ !+-] / || (!length && side == 2 && after && after < new_count)) {
    line = substr($0, 3) "\n"
    if (side == 1) {
        old = old "-" line
        before++
    } else {
        new = new "+" line
        after++
    }
    if (/^  / || !length) {
        context++
        minus = minus "-" line
        plus = plus "+" line
    }
}
END { emit() }
