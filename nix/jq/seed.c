#include <fcntl.h>
#include "jv_dtoa.h"

/* A single command-line instance owns the number conversion cache. */
static struct dtoa_context dtoa;
static void free_dtoa(void) { jvp_dtoa_context_free(&dtoa); }

struct dtoa_context *tsd_dtoa_context_get(void)
{
    static int ready;
    if (!ready)
    {
        jvp_dtoa_context_init(&dtoa);
        atexit(free_dtoa);
        ready = 1;
    }
    return &dtoa;
}

/* The seed runtime's localtime and mktime use UTC. */
char *tzname[] = {"UTC", "UTC"};
struct tm *localtime_r(const time_t *t, struct tm *result)
{
    struct tm *tm = localtime(t);
    if (!tm) return NULL;
    *result = *tm;
    return result;
}

/* jq computes the search path for modules relative to the input file. */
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

char *realpath(const char *path, char *buf)
{
    int fd = open(path, O_RDONLY);
    if (fd < 0) return NULL;
    int result = fcntl(fd, 50 /* F_GETPATH */, buf);
    close(fd);
    return result < 0 ? NULL : buf;
}

/* A binary64 value at or above 2^52 has no fractional bits. Keep
 * infinities and NaNs away from the integer conversion too. */
double modf(double x, double *integer)
{
    *integer = x;
    if (fabs(x) < 4503599627370496.0)
    {
        *integer = x > -1.0 && x < 1.0 ? x * 0.0 : (double)(long long)x;
    }
    if (x == 0.0) return x;
    if (x == *integer) return x < 0.0 ? -0.0 : 0.0;
    return x - *integer;
}

double floor(double x)
{
    double integer;
    double fraction = modf(x, &integer);
    return fraction < 0 ? integer - 1 : integer;
}
