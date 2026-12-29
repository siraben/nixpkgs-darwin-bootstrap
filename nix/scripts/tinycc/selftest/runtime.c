/* Radix padding, including GCC genopinit's exact %#08x formatting case. */
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <signal.h>
#include <unistd.h>

static long zero;
static long *data = &zero;
static int inc(int i) { return i + 1; }
static int (*fp)(int) = inc;
static struct { const char *name; int (*fn)(int); } table[] = { { "inc", inc } };

static int emit(const char *format, ...)
{
    va_list args;
    int result;
    va_start(args, format);
    result = vfprintf(stdout, format, args);
    va_end(args);
    return result;
}

int main(void)
{
    char buffer[128];
    struct { sigset_t mask; unsigned int guard; } s;
    if (data != &zero || *data || fp(41) != 42 || table[0].fn(41) != 42) return 1;
    if (strcmp(table[0].name, "inc")) return 2;
    s.guard = 12345;
    if (sigemptyset(&s.mask) || sigaddset(&s.mask, SIGTERM)) return 3;
    if (s.mask != 1U << (SIGTERM - 1) || s.guard != 12345) return 4;
    if (sigprocmask(SIG_BLOCK, 0, &s.mask) || s.guard != 12345) return 5;
    if (time(0) <= 0 || getpid() <= 1) return 6;
    if (putenv("BOOT_TEST_VAR=first") || putenv("BOOT_TEST_VAR=second")) return 7;
    if (!getenv("BOOT_TEST_VAR") || strcmp(getenv("BOOT_TEST_VAR"), "second")) return 8;

    fputs("FIRST", stdout);
    fputs("SECOND\n", stdout);
    printf("%02x %02x %04x %04X %04o %#o %#X\n",
           0, 12, 12, 12, 12, 12, 12);
    fprintf(stdout, "%#08x %#08X %#08x %#08X\n",
            0x10f10, 0x10f10, 0, 0);
    emit("%#08x %#08X %#08x %#08X\n", 12, 12, 0x12b2c, 0x12b2c);
    snprintf(buffer, sizeof(buffer), "%#8x|%-#8x|%#08o|%08d|%-08d|",
             12, 12, 12, -12, -12);
    puts(buffer);
    return 0;
}
