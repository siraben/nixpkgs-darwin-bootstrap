/* cctools expects Apple's umbrella header. Use the bootstrap libc's
 * own declarations for allocation, file access and string routines. */
#ifndef BOOTSTRAP_LIBC_H
#define BOOTSTRAP_LIBC_H
#include <alloca.h>
#include <fcntl.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <strings.h>
#include <sys/stat.h>
#include <unistd.h>
#endif
