/* GNU ln 5.0 predates -r. Compare complete components after resolving
 * the link's parent and the target, including any missing suffix. */
#include "config.h"
#include "canonicalize.h"
#include "dirname.h"
#include "xalloc.h"
#include <errno.h>

static char *relative_name(const char *from, const char *to)
{
    /* Skip the root and any shared directories. */
    ++from;
    ++to;
    while (*from && *to)
    {
        size_t n = strcspn(from, "/");
        if (n != strcspn(to, "/") || memcmp(from, to, n)) break;
        from += n;
        to += n;
        if (*from) ++from;
        if (*to) ++to;
    }

    /* Each remaining component of the parent contributes one "../". */
    char *path = xmalloc(3 * strlen(from) + strlen(to) + 2);
    char *p = path;
    while (*from)
    {
        memcpy(p, "../", 3);
        p += 3;
        from += strcspn(from, "/");
        if (*from) ++from;
    }
    if (*to)
        strcpy(p, to);
    else if (p == path)
        strcpy(p, ".");
    else
        p[-1] = 0;
    return path;
}

int relative_symlink(const char *source, const char *dest)
{
    char *parent = dir_name(dest);
    char *from = canonicalize_filename_mode(parent, CAN_MISSING, 0);
    char *to = from ? canonicalize_filename_mode(source, CAN_MISSING, 0) : NULL;
    char *path = to ? relative_name(from, to) : NULL;
    int result = path ? symlink(path, dest) : -1;
    int saved_errno = errno;
    free(path);
    free(to);
    free(from);
    free(parent);
    errno = saved_errno;
    return result;
}
