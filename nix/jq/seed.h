/* jq on the single-threaded, little-endian bootstrap libc. */
#include <float.h>
#include <limits.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>

#define IEEE_8087 1
#define STDIN_FILENO 0
#define STDOUT_FILENO 1
#define STDERR_FILENO 2
#define HAVE_ALLOCA_H 1
#define HAVE_ISATTY 1
#define HAVE_SETLOCALE 1
#define HAVE_GETENTROPY 1
#define HAVE_GETTIMEOFDAY 1
#define HAVE_GMTIME 1
#define HAVE_LOCALTIME_R 1
#define HAVE_STRFTIME 1
#define HAVE_TIMEGM 1
#define timegm mktime
#define HAVE_FLOOR 1
#define HAVE_MODF 1
#define HAVE_LOG 1
#define HAVE_EXP 1
#define HAVE_FREXP 1
#define HAVE_LDEXP 1
#define HAVE_FABS 1

#define NAN (0.0 / 0.0)
#define INFINITY (1.0 / 0.0)
#define isnan(x) ((x) != (x))
#define isinf(x) (fabs(x) == INFINITY)
#define isnormal(x) (fabs(x) >= DBL_MIN && fabs(x) <= DBL_MAX)

char *dirname(char *);
char *realpath(const char *, char *);
struct tm *localtime_r(const time_t *, struct tm *);
extern char *tzname[];
