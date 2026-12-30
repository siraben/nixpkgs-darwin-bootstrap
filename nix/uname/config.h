#ifndef UNAME_CONFIG_H
#define UNAME_CONFIG_H

#define PACKAGE "coreutils"
#define PACKAGE_BUGREPORT "bug-coreutils@gnu.org"
#define LOCALEDIR ""
#define HOST_OPERATING_SYSTEM "Darwin"
#define STDC_HEADERS 1
#define HAVE_DECL_FREE 1
#define HAVE_DECL_GETENV 1
#define HAVE_DECL_GETEUID 1
#define HAVE_DECL_GETLOGIN 1
#define HAVE_DECL_GETUID 1
#define HAVE_DECL_LSEEK 1
#define HAVE_DECL_MALLOC 1
#define HAVE_DECL_MEMCHR 1
#define HAVE_DECL_REALLOC 1
#define HAVE_DECL_STRSTR 1
#define HAVE_DECL_STRTOUL 1
#define HAVE_LOCALE_H 1
#define HAVE_DIRENT_H 1
#define HAVE_FCNTL_H 1
#define HAVE_LIMITS_H 1
#define HAVE_MKFIFO 1
#define HAVE_MALLOC 1
#define HAVE_REALLOC 1
#define HAVE_STDLIB_H 1
#define HAVE_STDBOOL_H 1
#define HAVE_STRING_H 1
#define HAVE_STRERROR 1
#define HAVE_DECL_STRERROR 1
#define HAVE_DECL___FPENDING 0
#define HAVE_SYS_PARAM_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_SYSCTL 1
#define HAVE_SYS_SYSCTL_H 1
#define HAVE_UNISTD_H 1
#define HAVE_UTIME_H 1
#define HAVE_STRUCT_UTIMBUF 1
#define PENDING_OUTPUT_N_BYTES (fflush(fp) != 0)
#define mbstate_t int
#define MB_LEN_MAX 1

/* XNU bsd/sys/sysctl.h */
#define CTL_HW 6
#define HW_MACHINE 1
#define HW_MODEL 2
#define HW_MACHINE_ARCH 12
#define KERN_OSTYPE 1
#define KERN_VERSION 4

#include <stddef.h>
#include <limits.h>
#include <locale.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#endif
