#ifndef _DARWIN_BOOTSTRAP_SYS_STAT_H
#define _DARWIN_BOOTSTRAP_SYS_STAT_H
#ifdef __cplusplus
extern "C" {
#endif
typedef long long off_t;
typedef unsigned short mode_t;
typedef int dev_t;
typedef unsigned short nlink_t;
typedef unsigned int uid_t;
typedef unsigned int gid_t;
typedef unsigned long long ino_t;
typedef long blkcnt_t;
typedef int blksize_t;
#ifndef _STRUCT_TIMESPEC
#define _STRUCT_TIMESPEC struct timespec
struct timespec { long tv_sec; long tv_nsec; };
#endif
struct stat {
  dev_t st_dev;
  mode_t st_mode;
  nlink_t st_nlink;
  ino_t st_ino;
  uid_t st_uid;
  gid_t st_gid;
  dev_t st_rdev;
  struct timespec st_atimespec;
  struct timespec st_mtimespec;
  struct timespec st_ctimespec;
  struct timespec st_birthtimespec;
  off_t st_size;
  blkcnt_t st_blocks;
  blksize_t st_blksize;
  unsigned int st_flags;
  unsigned int st_gen;
  int st_lspare;
  long st_qspare[2];
};
#define st_atime st_atimespec.tv_sec
#define st_mtime st_mtimespec.tv_sec
#define st_ctime st_ctimespec.tv_sec
/*
 * On Darwin x86_64 the default `struct stat` is the 64-bit-inode layout, but
 * libSystem exposes it under the `$INODE64`-suffixed symbols; the plain
 * `_stat`/`_fstat` symbols are the legacy 32-bit-inode variants with a
 * different field layout. Apple's linker rewrites the references, but the
 * binutils `ld` used from gcc-10 onward does not, so a gcc-compiled binary
 * linking libSystem would otherwise call the legacy stat and misread st_mode
 * (e.g. genmatch seeing a regular file as a block device). Bind the 64-bit
 * variant explicitly for gcc; tcc-compiled binaries use the bootstrap libc's
 * own syscall-based stat (boot_stat) and keep the plain symbol.
 *
 * Exception: the from-seed chain links gcc-compiled objects (e.g. gcc-10's
 * build/genmatch, and gcc-4.6 g++ output via gxx-bootstrap-wrapper.sh) with
 * the chain tcc link path, NOT binutils ld — they resolve against the
 * bootstrap libc, whose plain `fstat`/`stat` already do the 64-bit stat64
 * syscall and fill this 64-bit `struct stat`.  There the `$INODE64` symbols
 * don't exist (the chain link reports e.g. "Target label ELF_fstat_INODE64
 * is not valid"), so those objects are compiled with -D__BOOT_PLAIN_STAT__
 * to keep the plain symbol for gcc too.
 */
#if defined(__GNUC__) && !defined(__TINYC__) && !defined(__BOOT_PLAIN_STAT__)
int stat(const char *, struct stat *) __asm__("_stat$INODE64");
int fstat(int, struct stat *) __asm__("_fstat$INODE64");
int fstatat(int, const char *, struct stat *, int) __asm__("_fstatat$INODE64");
int lstat(const char *, struct stat *) __asm__("_lstat$INODE64");
#else
int stat(const char *, struct stat *);
int fstat(int, struct stat *);
int fstatat(int, const char *, struct stat *, int);
int lstat(const char *, struct stat *);
#endif
int chmod(const char *, mode_t);
int fchmod(int, mode_t);
int mkfifo(const char *, mode_t);
int chown(const char *, unsigned int, unsigned int);
int mkdir(const char *, mode_t);
int mknod(const char *, mode_t, dev_t);
#define S_IFMT 0170000
#define S_IFREG 0100000
#define S_IFDIR 0040000
#define S_IFLNK 0120000
#define S_IFIFO 0010000
#define S_IFBLK 0060000
#define S_IFCHR 0020000
#define S_IFSOCK 0140000
#define S_ISUID 04000
#define S_ISGID 02000
#define S_ISVTX 01000
#define S_IRWXU 0700
#define S_IRWXG 0070
#define S_IRWXO 0007
#define S_IRUSR 0400
#define S_IWUSR 0200
#define S_IXUSR 0100
#define S_IRGRP 0040
#define S_IWGRP 0020
#define S_IXGRP 0010
#define S_IROTH 0004
#define S_IWOTH 0002
#define S_IXOTH 0001
#define S_ISREG(m) (((m) & S_IFMT) == S_IFREG)
#define S_ISDIR(m) (((m) & S_IFMT) == S_IFDIR)
#define S_ISLNK(m) (((m) & S_IFMT) == S_IFLNK)
#define S_ISFIFO(m) (((m) & S_IFMT) == S_IFIFO)
#define S_ISBLK(m) (((m) & S_IFMT) == S_IFBLK)
#define S_ISCHR(m) (((m) & S_IFMT) == S_IFCHR)
#define S_ISSOCK(m) (((m) & S_IFMT) == S_IFSOCK)
#ifdef __cplusplus
}
#endif
#endif
