#include <errno.h>
#include "poll.h"

extern long bsd_call(int number, ...);

int poll(struct pollfd *fds, unsigned int count, int timeout)
{
    long result = bsd_call(230, fds, count, timeout); /* XNU SYS_poll */
    if (result >= 0) return result;
    errno = -result;
    return -1;
}
