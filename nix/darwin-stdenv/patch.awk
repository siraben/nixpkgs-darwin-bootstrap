# Reproduce fetchpatch for the six pinned diffs. Each starts with Git
# headers, lists paths in order and needs no timestamp or function names.
# The final hash still comes from the Nixpkgs recipe.
/^diff --git / {
    emit = 0
    path = substr($3, 3)
    if (package == "cups") emit = path != "CHANGES.md"
    if (package == "sqlite") emit = path == "test/testrunner.tcl"
    if (package == "locale") emit = path ~ /^(colldef|mklocale)\//
    header = 1
    next
}
!emit { next }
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
