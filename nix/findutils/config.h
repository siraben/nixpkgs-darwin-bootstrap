/* TinyCC with the stage 1 C library and the C locale. */
#ifndef FINDUTILS_CONFIG_H
#define FINDUTILS_CONFIG_H

#define PACKAGE "findutils"
#define FINDUTILS 1
#define _GNU_SOURCE 1
#define STDC_HEADERS 1
#define PROTOTYPES 1
#define FLEXIBLE_ARRAY_MEMBER
#define MB_LEN_MAX 1
#define STDIN_FILENO 0
#define ARG_MAX 262144

#define HAVE_DECL_GETENV 1
#define HAVE_DECL_STRTOULL 1
#define HAVE_DIRENT_H 1
#define HAVE_FCHDIR 1
#define HAVE_FCNTL_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_LIMITS_H 1
#define HAVE_LOCALE_H 1
#define HAVE_LONG_LONG_INT 1
#define HAVE_SETLOCALE 1
#define HAVE_STDINT_H 1
#define HAVE_STRING_H 1
#define HAVE_STRUCT_STAT_ST_BLOCKS 1
#define HAVE_SYS_MOUNT_H 1
#define HAVE_SYS_PARAM_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_SYS_WAIT_H 1
#define HAVE_UNISTD_H 1
#define HAVE_UNSIGNED_LONG_LONG_INT 1

/* gnulib's getfsstat path calls this FSSTAT even on struct statfs. */
#define MOUNTED_GETFSSTAT 1
#define HAVE_STRUCT_FSSTAT_F_FSTYPENAME 1
#define GNULIB_CANONICALIZE 1
#define _REGEX_LARGE_OFFSETS 1
#define __getopt_argv_const const

/* The seed matcher lacks FNM_CASEFOLD. Use GNU's matcher for -iname. */
#define fnmatch rpl_fnmatch
#define strcoll strcmp

/* The stream is opaque. Flush output before gnulib checks ferror. */
#define HAVE_DECL___FPENDING 0
#define PENDING_OUTPUT_N_BYTES (fp != stdin && fflush(fp) != 0)

#include <stddef.h>
char *strndup(const char *, size_t);
size_t strnlen(const char *, size_t);
#endif
