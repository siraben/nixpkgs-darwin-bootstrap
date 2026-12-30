/* XNU bsd/sys/poll.h. The xz command waits on the stream descriptor
 * and a pipe used for signal notifications. */
struct pollfd
{
    int fd;
    short events;
    short revents;
};

#define POLLIN 0x0001
#define POLLOUT 0x0004

int poll(struct pollfd *, unsigned int, int);
