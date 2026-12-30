/* XZ Utils on x86_64 Darwin without pthreads. */
#define PACKAGE "xz"
#define PACKAGE_NAME "XZ Utils"
#define PACKAGE_BUGREPORT "xz@tukaani.org"
#define PACKAGE_URL "https://tukaani.org/xz/"
#define LOCALEDIR ""
#define NDEBUG 1
#define SIZEOF_SIZE_T 8
#define STDC_HEADERS 1
#define TUKLIB_FAST_UNALIGNED_ACCESS 1

/* XNU bsd/sys/fcntl.h and bsd/sys/sysctl.h. The sysctl backend calls
 * its 64-bit RAM query HW_PHYSMEM64. Darwin names it HW_MEMSIZE. */
#define O_NOCTTY 0x00020000
#define TUKLIB_PHYSMEM_SYSCTL 1
#define CTL_HW 6
#define HW_PHYSMEM64 24
#define ASSUME_RAM 128

#define HAVE_INTTYPES_H 1
#define HAVE_STDBOOL_H 1
#define HAVE_STDINT_H 1
#define HAVE_STDIO_H 1
#define HAVE_STDLIB_H 1
#define HAVE_STRINGS_H 1
#define HAVE_STRING_H 1
#define HAVE_STRUCT_STAT_ST_ATIMESPEC_TV_NSEC 1
#define HAVE_SYS_PARAM_H 1
#define HAVE_SYS_STAT_H 1
#define HAVE_SYS_TYPES_H 1
#define HAVE_UINTPTR_T 1
#define HAVE_UNISTD_H 1
#define HAVE_UTIMES 1
#define HAVE_VASPRINTF 1
#define HAVE__BOOL 1
