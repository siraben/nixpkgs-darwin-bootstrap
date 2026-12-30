/* Interfaces available to GNU sed in the bootstrap libc. */
#define PACKAGE "sed"
#define VERSION "4.0.9"
#define SED_FEATURE_VERSION "4.0"
#define ENABLE_NLS 0
#define HAVE_ALLOCA_H 1
#define HAVE_FCHMOD 1
#define HAVE_FCNTL_H 1
#define HAVE_MEMCPY 1
#define HAVE_MEMMOVE 1
#define HAVE_STDLIB_H 1
#define HAVE_STRCHR 1
#define HAVE_STRING_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UNISTD_H 1
/* The portable obstack macros return char *. Enable sed's typed casts. */
#define VOID void
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
size_t getline(char **, size_t *, FILE *);
