#include <darwin/x86_64/syscall.h>
#include <mes/lib.h>
#include <fcntl.h>
#include <errno.h>

/* Mes uses the Linux flag values on both sides of the compiler handoff.
   Translate them once, where we enter the Darwin kernel. */
#define DARWIN_O_APPEND 0x0008
#define DARWIN_O_CREAT  0x0200
#define DARWIN_O_TRUNC  0x0400
#define DARWIN_O_EXCL   0x0800

int
__darwin_open_flags (int flags)
{
  int result = flags & 3;
  if (flags & O_CREAT)
    result = result | DARWIN_O_CREAT;
  if (flags & O_EXCL)
    result = result | DARWIN_O_EXCL;
  if (flags & O_TRUNC)
    result = result | DARWIN_O_TRUNC;
  if (flags & O_APPEND)
    result = result | DARWIN_O_APPEND;
  return result;
}

int
_open3 (char const *file_name, int flags, int mask)
{
  long long_file_name = cast_charp_to_long (file_name);
  int r = _sys_call3 (SYS_open, long_file_name, __darwin_open_flags (flags), mask);
  __ungetc_init ();
  if (r > 2)
    {
      if (r >= __FILEDES_MAX)
        {
          _sys_call1 (SYS_close, r);
          errno = EMFILE;
          return -1;
        }
      __ungetc_clear (r);
      __buffered_read_clear (r);
    }
  return r;
}
