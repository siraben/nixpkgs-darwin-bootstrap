#ifndef _DARWIN_BOOTSTRAP_SYS_WAIT_H
#define _DARWIN_BOOTSTRAP_SYS_WAIT_H
#ifdef __cplusplus
extern "C" {
#endif
#include <sys/resource.h>
#define WNOHANG 1
/* The low seven bits hold the terminating signal. A normal exit
   stores the child's status in the next byte. */
#define WTERMSIG(status) ((status) & 0x7f)
#define WIFEXITED(status) (WTERMSIG(status) == 0)
#define WEXITSTATUS(status) (((status) >> 8) & 0xff)
#define WIFSIGNALED(status) (WTERMSIG(status) != 0 && WTERMSIG(status) != 0x7f)
#define WSTOPSIG(status) ((status) >> 8)
#define WIFCONTINUED(status) (WTERMSIG(status) == 0x7f && WSTOPSIG(status) == 0x13)
#define WIFSTOPPED(status) (WTERMSIG(status) == 0x7f && WSTOPSIG(status) != 0x13)
#define WCOREDUMP(status) ((status) & 0x80)
int wait(int *);
int wait4(int, int *, int, struct rusage *);
int waitpid(int, int *, int);
#ifdef __cplusplus
}
#endif
#endif
