/* The seed libc already handles signals and waitpid. These remaining
 * process-group operations follow XNU's bsd/sys/ttycom.h and
 * bsd/kern/syscalls.master. */
#include <errno.h>
#include <sys/ioctl.h>
#include <sys/types.h>

extern long bsd_call(int number, ...);

pid_t tcgetpgrp(int fd)
{
    pid_t group;
    if (ioctl(fd, 0x40047477UL, &group) < 0) return -1; /* TIOCGPGRP */
    return group;
}

int tcsetpgrp(int fd, pid_t group)
{
    return ioctl(fd, 0x80047476UL, &group); /* TIOCSPGRP */
}

int setpgid(pid_t pid, pid_t group)
{
    long result = bsd_call(82, pid, group);
    if (result >= 0) return result;
    errno = -result;
    return -1;
}
