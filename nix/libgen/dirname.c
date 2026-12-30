/* Both jq and xz supply a writable copy of the path. */
#include <string.h>
#include "libgen.h"

char *dirname(char *path)
{
    if (!path || !*path) return ".";
    char *p = path + strlen(path);
    while (p > path && p[-1] == '/')
        --p;
    while (p > path && p[-1] != '/')
        --p;
    if (p == path && *path != '/') return ".";
    while (p > path + 1 && p[-1] == '/')
        --p;
    if (p == path) ++p;
    *p = 0;
    return path;
}
