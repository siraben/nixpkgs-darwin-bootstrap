# Keep the file headers and hunks selected by the pinned fetchpatch
# recipes. The caller verifies each normalized patch against Nixpkgs.
# Debian diffs start with a mail header instead of a Git file record.
package == "unzip" && /^--- a\// { emit = header = 1 }
/^diff --git / {
    emit = 0
    path = substr($3, 3)
    if (package == "tcl") emit = path == "unix/tcl.m4" || path == "unix/configure.ac"
    if (package == "cups") emit = path != "CHANGES.md"
    if (package == "sqlite") emit = path == "test/testrunner.tcl"
    if (package == "locale") emit = path ~ /^(colldef|mklocale)\//
    header = 1
    next
}
!emit { next }
# The Tcl mirror renamed configure.in after the patch was pinned.
header && package == "tcl" { sub(/configure[.]ac$/, "configure.in") }
header && /^--- / {
    # Apple's update deleted colldef and mklocale. Nixpkgs reverses
    # those deletions so the older tools can use the original files.
    if (package == "locale") {
        print "reverted:"
        print "--- /dev/null"
        print "+++ " $2
    } else print
    next
}
header && /^\+\+\+ / {
    if (package != "locale") print
    else if ($2 != "/dev/null") exit 1
    header = 0
    next
}
header { next }
/^@@ / {
    if (package == "locale") {
        if ($3 != "+0,0") exit 1
        print "@@ -0,0 +" substr($2, 2) " @@"
    } else print "@@", $2, $3, "@@"
    next
}
package == "locale" {
    if (sub(/^-/, "+") != 1) exit 1
}
{ print }
