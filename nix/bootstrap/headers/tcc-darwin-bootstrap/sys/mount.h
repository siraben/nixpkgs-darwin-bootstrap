#ifndef _DARWIN_BOOTSTRAP_SYS_MOUNT_H
#define _DARWIN_BOOTSTRAP_SYS_MOUNT_H

#include <sys/types.h>

#define MNT_WAIT 1
#define MNT_NOWAIT 2
#define MFSTYPENAMELEN 16

/* The kernel copies an array of these records. Keep the reserved words
 * at the end so the second record also starts at the right address. */
struct statfs
{
    unsigned int f_bsize;
    int f_iosize;
    unsigned long long f_blocks, f_bfree, f_bavail, f_files, f_ffree;
    struct
    {
        int val[2];
    } f_fsid;
    uid_t f_owner;
    unsigned int f_type, f_flags, f_fssubtype;
    char f_fstypename[MFSTYPENAMELEN];
    char f_mntonname[1024], f_mntfromname[1024];
    unsigned int f_flags_ext, f_reserved[7];
};

#ifdef __cplusplus
extern "C"
{
#endif
    int statfs(const char *, struct statfs *);
    int fstatfs(int, struct statfs *);
    int getfsstat(struct statfs *, int, int);
#ifdef __cplusplus
}
#endif
#endif
