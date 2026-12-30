/* Read the running kernel's names directly. In particular, config.guess
 * needs the machine reported to this process rather than a build triple. */
#include "config.h"
#include <sys/sysctl.h>
#include <sys/utsname.h>

static int field(int domain, int selector, char *buffer, size_t length)
{
    int query[] = {domain, selector};
    return sysctl(query, 2, buffer, &length, NULL, 0);
}

int uname(struct utsname *name)
{
    if (field(CTL_KERN, KERN_OSTYPE, name->sysname, sizeof name->sysname) ||
        gethostname(name->nodename, sizeof name->nodename) ||
        field(CTL_KERN, KERN_OSRELEASE, name->release, sizeof name->release) ||
        field(CTL_KERN, KERN_VERSION, name->version, sizeof name->version) ||
        field(CTL_HW, HW_MACHINE, name->machine, sizeof name->machine))
        return -1;
    return 0;
}
