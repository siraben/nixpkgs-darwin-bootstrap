/* C locale and 64-bit file offsets in the seed C library. */
#ifndef PATCH_CONFIG_H
#define PATCH_CONFIG_H

#define PACKAGE_NAME "GNU patch"
#define PACKAGE_BUGREPORT "bug-patch@gnu.org"
#define STDC_HEADERS 1
#define PROTOTYPES 1
#define RETSIGTYPE void
#define mbstate_t int
#define TIME_WITH_SYS_TIME 1

#define HAVE_DECL_GETENV 1
#define HAVE_DECL_MALLOC 1
#define HAVE_DECL_STRERROR 1
#define HAVE_DIRENT_H 1
#define HAVE_FCNTL_H 1
#define HAVE_GETEUID 1
#define HAVE_GETUID 1
#define HAVE_INTTYPES_H 1
#define HAVE_LIMITS_H 1
#define HAVE_MALLOC 1
#define HAVE_MEMCHR 1
#define HAVE_RAISE 1
#define HAVE_REALLOC 1
#define HAVE_SIGACTION 1
#define HAVE_SIGPROCMASK 1
#define HAVE_STDLIB_H 1
#define HAVE_STRERROR 1
#define HAVE_STRING_H 1
#define HAVE_STRUCT_UTIMBUF 1
#define HAVE_UNISTD_H 1
#define HAVE_UTIME_H 1
#define HAVE_VPRINTF 1
#endif
