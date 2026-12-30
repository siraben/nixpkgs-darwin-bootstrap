/* The bootstrap libc must run both Make and the GCC code generators. */
#include <dirent.h>
#include <stdio.h>
#include <math.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <signal.h>
#include <setjmp.h>
#include <unistd.h>
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <utime.h>

static long zero;
static long *data = &zero;
static int inc(int i) { return i + 1; }
static int (*fp)(int) = inc;
static struct
{
    const char *name;
    int (*fn)(int);
} table[] = {{"inc", inc}};

static int check_temporary_names(void)
{
    char file[] = "temp-XXXXXX", dir[] = "temp-XXXXXX";
    struct stat st;
    int fd = mkstemp(file);
    if (fd < 0 || fstat(fd, &st) || (st.st_mode & 0777) != 0600) return 59;
    if (!mkdtemp(dir) || stat(dir, &st) || !S_ISDIR(st.st_mode) ||
        (st.st_mode & 0777) != 0700)
        return 60;
    if (close(fd) || unlink(file) || rmdir(dir)) return 61;
    return 0;
}

static int emit(const char *format, ...)
{
    va_list args;
    int result;
    va_start(args, format);
    result = vfprintf(stdout, format, args);
    va_end(args);
    return result;
}

/* Gawk returns from user functions with longjmp. Exercise the same
 * jump buffer twice, including the special result for zero. */
static void resume(jmp_buf env, int value) { longjmp(env, value); }

static int check_jump(void)
{
    jmp_buf env;
    switch (setjmp(env))
    {
        case 0:
            resume(env, 0);
            return 45;
        case 1:
            resume(env, -3);
            return 46;
        case -3:
            return 0;
    }
    return 47;
}

/* Make's jobserver must distinguish an empty pipe from a closed one. */
static int check_pipe(void)
{
    int fd[2];
    char token;
    if (pipe(fd) || fcntl(fd[0], F_SETFL, O_NONBLOCK)) return 40;
    if (read(fd[0], &token, 1) != -1 || errno != EAGAIN) return 41;
    if (write(fd[1], "+", 1) != 1 || close(fd[1])) return 42;
    if (read(fd[0], &token, 1) != 1 || token != '+') return 43;
    if (read(fd[0], &token, 1) != 0 || close(fd[0])) return 44;
    return 0;
}

static int check_streams(void)
{
    char data[4];
    if (!stdin || fileno(stdin) != 0 || fileno(stdout) != 1 || fileno(stderr) != 2)
        return 48;
    FILE *out = fopen("test-data", "w");
    if (!out || fwrite("abc", 1, 3, out) != 3) return 14;
    if (getc(out) != EOF || !ferror(out) || feof(out)) return 15;
    clearerr(out);
    if (ferror(out) || fclose(out)) return 16;

    FILE *in = fopen("test-data", "r");
    if (!in || fread(data, 0, 2, in) || ftell(in) != 0) return 17;
    if (fread(data, 2, 2, in) != 1 || !feof(in) || ferror(in)) return 18;
    if (memcmp(data, "abc", 3) || ungetc('c', in) != 'c' || feof(in)) return 19;
    fpos_t position;
    if (fgetpos(in, &position) || position != 2 || getc(in) != 'c' || getc(in) != EOF)
        return 20;
    if (fsetpos(in, &position) || getc(in) != 'c') return 57;
    if (fseek(in, 0, SEEK_SET) || feof(in) || getc(in) != 'a') return 21;
    if (fseek(in, 1, SEEK_CUR) || getc(in) != 'c') return 22;
    if (ungetc('z', in) != 'z' || fpurge(in) || getc(in) != EOF || fclose(in))
        return 56;

    /* Verify the mode and timestamps that install and touch leave on disk. */
    struct stat info;
    struct utimbuf times = {946684800, 946684801};
    if (chmod("test-data", 0751) || utime("test-data", &times)) return 23;
    if (stat("test-data", &info) || (info.st_mode & 0777) != 0751) return 24;
    if (info.st_mtime != times.modtime) return 25;
    if (rename("missing-input", "test-data") != -1 || errno != ENOENT) return 26;
    if (stat("test-data", &info) || info.st_size != 3) return 27;

    if (opendir("test-data") || errno != ENOTDIR) return 31;
    DIR *dir = opendir(".");
    if (!dir || fstat(dirfd(dir), &info) || !S_ISDIR(info.st_mode)) return 32;
    int found = 0;
    struct dirent *entry;
    errno = 0;
    while ((entry = readdir(dir)))
    {
        if (!strcmp(entry->d_name, "test-data")) found++;
    }
    if (errno || found != 1 || closedir(dir)) return 33;

    /* Calendar conversion used by touch -t, including a leap day. */
    struct tm leap = {56, 34, 12, 29, 1, 100, 0, 0, -1};
    if (mktime(&leap) != 951827696 || leap.tm_yday != 59) return 28;
    time_t before = -5;
    return strcmp(ctime(&before), "Wed Dec 31 23:59:55 1969\n") ? 29 : 0;
}

static volatile sig_atomic_t caught;
static void record_signal(int sig) { caught = sig; }

static int check_signals(void)
{
    sigset_t mask, blocked;
    /* A 64-bit store here once corrupted the next word in GNU Make. */
    struct
    {
        sigset_t mask;
        unsigned int guard;
    } pending = {0, 12345};
    if (sigemptyset(&mask) || sigaddset(&mask, SIGUSR1)) return 3;
    if (sigprocmask(SIG_BLOCK, &mask, &blocked)) return 4;
    if (signal(SIGUSR1, record_signal) == SIG_ERR || raise(SIGUSR1)) return 5;
    if (caught || sigpending(&pending.mask) || pending.guard != 12345) return 51;
    if (sigismember(&pending.mask, SIGUSR1) != 1) return 55;
    if (sigprocmask(SIG_UNBLOCK, &mask, 0) || caught != SIGUSR1) return 52;
    if (signal(SIGUSR1, SIG_IGN) != record_signal || raise(SIGUSR1)) return 53;
    if (sigprocmask(SIG_SETMASK, &blocked, 0)) return 54;
    return 0;
}

static FILE *pending;
static void finish_word(void) { fputs("g", pending); }
static void continue_word(void) { fputs("in", pending); }

int main(int argc, char **argv)
{
    /* tar asks execlp to pass "-d". Cross the register/stack boundary
     * as well, preserving an empty argument and a word with a space. */
    if (!strcmp(argv[0], "filter")) return argc == 2 && !strcmp(argv[1], "-d") ? 0 : 62;
    if (!strcmp(argv[0], "arguments"))
        return argc == 7 && !strcmp(argv[1], "one") && !strcmp(argv[2], "") &&
                       !strcmp(argv[3], "two words") && !strcmp(argv[4], "four") &&
                       !strcmp(argv[5], "five") && !strcmp(argv[6], "six")
                   ? 0
                   : 63;
    if (argc == 2 && !strcmp(argv[1], "--execl"))
        return execl(argv[0], "arguments", "one", "", "two words", "four", "five",
                     "six", (char *)0);
    if (argc == 2 && !strcmp(argv[1], "--execlp"))
        return execlp("runtime", "filter", "-d", (char *)0);

    /* Formatting, puts and exit must all use the same stream buffer. */
    static char output[17];
    if (setvbuf(stdout, output, _IOFBF, sizeof(output))) return 34;
    char buffer[128], *end;
    union
    {
        double d;
        unsigned long bits;
    } d;
    union
    {
        float f;
        unsigned int bits;
    } f;
    int exponent;
    if (data != &zero || *data || fp(41) != 42 || table[0].fn(41) != 42) return 1;
    if (strcmp(table[0].name, "inc")) return 2;
    if (time(0) <= 0 || getpid() <= 1 || getppid() <= 0 || getpgrp() <= 0) return 6;
    if (putenv("BOOT_TEST_VAR=first") || putenv("BOOT_TEST_VAR=second")) return 7;
    if (!getenv("BOOT_TEST_VAR") || strcmp(getenv("BOOT_TEST_VAR"), "second")) return 8;

    /* These constants were silently compiled as zero without HAVE_FLOAT. */
    d.d = 0.69314718055994530942;
    if (d.bits != 0x3fe62e42fefa39efUL || 0x1.5p+4 != 21) return 9;
    f.f = 3.5f;
    if (f.bits != 0x40600000) return 10;
    d.d = strtod("-4.9406564584124654e-324x", &end);
    if (d.bits != 0x8000000000000001UL || *end != 'x') return 11;
    if (ldexp(frexp(d.d, &exponent), -1073) != d.d || exponent != -1073) return 12;
    f.f = strtof("1.000000059604644775390625", 0);
    if (f.bits != 0x3f800000) return 13;
    printf("%.2f %.2f %.0f %.16f\n", 0.125, -0.375, 9.5, 0.69314718055994530942);

    /* Gawk uses %.6g for ordinary number-to-string conversions. */
    printf("%g %.3g %.3g %#.3g %+.2E\n", 3.75, 999.5, 0.00009999, 1.0, 0.125);

    /* Include GCC genopinit's exact %#08x formatting case. */
    fputs("FIRST", stdout);
    fputs("SECOND\n", stdout);
    printf("%02x %02x %04x %04X %04o %#o %#X\n", 0, 12, 12, 12, 12, 12, 12);
    fprintf(stdout, "%#08x %#08X %#08x %#08X\n", 0x10f10, 0x10f10, 0, 0);
    emit("%#08x %#08X %#08x %#08X\n", 12, 12, 0x12b2c, 0x12b2c);
    snprintf(buffer, sizeof(buffer), "%#8x|%-#8x|%#08o|%08d|%-08d|", 12, 12, 12, -12,
             -12);
    puts(buffer);
    /* Overflow must leave a growing array and its original contents intact. */
    char *items = calloc(4, 1);
    if (!items || items[3] || calloc((size_t)-1, 2)) return 35;
    items[3] = 42;
    if (realloc(items, (size_t)-1) || items[3] != 42) return 36;
    items = realloc(items, 64);
    if (!items || items[3] != 42) return 37;

    /* Move overlapping bytes in both directions, then copy forward again. */
    memcpy(items, "abcd", 5);
    memmove(items + 1, items, 5);
    if (strcmp(items, "aabcd")) return 38;
    memmove(items, items + 1, 5);
    memcpy(items + 5, items, 5);
    if (strcmp(items + 5, "abcd")) return 39;
    free(items);
    /* The next allocation can reuse those nonzero bytes. */
    items = calloc(64, 1);
    if (!items || items[0] || items[5]) return 58;
    free(items);

    int result = check_temporary_names();
    if (result) return result;
    result = check_signals();
    if (result) return result;
    result = check_jump();
    if (result) return result;
    result = check_pipe();
    if (result) return result;
    result = check_streams();
    if (result) return result;

    /* Leave this file open. The driver checks the final partial block
     * after main returns through the bootstrap entry point. */
    pending = fopen("on-exit", "w");
    if (!pending || fputs("pend", pending) < 0 || ftell(pending) != 4) return 30;
    if (atexit(finish_word) || atexit(continue_word)) return 50;
    return 0;
}
