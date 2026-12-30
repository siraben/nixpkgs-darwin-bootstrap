#ifndef SEED_COREUTILS_CONFIG_H
#define SEED_COREUTILS_CONFIG_H

#include "coreutils.h"
#define _GNU_SOURCE 1
#define __USE_GNU 1
#define HAVE_DECL_DIRFD 1
#define HAVE_DECL_STRTOL 1
#define HAVE_DECL_STRTOLL 1
#define HAVE_DECL_STRTOULL 1
#define HAVE_ALLOCA_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_MOUNT_H 1
#define HAVE_STRUCT_STATFS 1
#define HAVE_STRUCT_STATFS_F_FSTYPENAME 1
/* XNU bsd/sys/types.h splits dev_t into an 8-bit major and 24-bit minor. */
#define major(x) (((unsigned int)(x) >> 24) & 0xff)
#define minor(x) ((x) & 0xffffff)
#define HAVE_SYS_TIME_H 1
#define TIME_WITH_SYS_TIME 1
#define HAVE_STRUCT_TIMESPEC 1
#define HAVE_STDINT_H 1
#define HAVE_INTTYPES_H 1
#define HAVE_RMDIR 1
#define HAVE_GETCWD 1
#define FILESYSTEM_PREFIX_LEN(name) 0
#define ISSLASH(c) ((c) == '/')
#define RMDIR_ERRNO_NOT_EMPTY ENOTEMPTY
#define LSTAT_FOLLOWS_SLASHED_SYMLINK 1

#endif
