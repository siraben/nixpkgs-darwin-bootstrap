/* NYACC can put back a whole token. Keep one stack per open input.
 * Mes's first malloc cannot free, so recycle the cells as we read.
 * The maximum number allocated is the peak number of unread bytes. */
#include <mes/lib.h>
#include <stdlib.h>
#include <unistd.h>
#include <string.h>

struct pushed_byte
{
    int byte;
    struct pushed_byte* next;
};

struct pushed_byte** pending;
struct pushed_byte* spare;

void __ungetc_init(void)
{
    if (pending) return;
    pending = malloc(__FILEDES_MAX * sizeof(struct pushed_byte*));
    if (!pending) exit(1);
    memset(pending, 0, __FILEDES_MAX * sizeof(struct pushed_byte*));
}

int fdungetc(int c, int fd)
{
    if (c < 0 || fd < 0 || fd >= __FILEDES_MAX) return -1;
    __ungetc_init();
    struct pushed_byte* head = spare;
    if (head)
        spare = head->next;
    else
    {
        head = malloc(sizeof(struct pushed_byte));
        if (!head) exit(1);
    }
    head->byte = c;
    head->next = pending[fd];
    pending[fd] = head;
    return c;
}

int fdgetc(int fd)
{
    if (fd < 0 || fd >= __FILEDES_MAX) return -1;
    __ungetc_init();
    struct pushed_byte* head = pending[fd];
    if (head)
    {
        pending[fd] = head->next;
        head->next = spare;
        spare = head;
        return head->byte;
    }

    char c;
    if (read(fd, &c, 1) != 1) return -1;
    return c & 255;
}

void __ungetc_clear(int fd)
{
    if (fd < 0 || fd >= __FILEDES_MAX) return;
    __ungetc_init();
    while (pending[fd])
        fdgetc(fd);
}
