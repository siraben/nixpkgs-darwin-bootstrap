typedef unsigned long size_t;
typedef long FILE;

int errno;
int sys_nerr;
char *sys_errlist[1];
char *empty_environ[1];
char **environ = empty_environ;
/* A null FILE means no open file to sed and all streams to fflush.
 * Give stdin a distinct address, even though its descriptor is zero. */
static FILE input_stream;
FILE *stdin = &input_stream;
FILE *stdout = (FILE *)1;
FILE *stderr = (FILE *)2;
/* Darwin's <stdio.h> maps stdin/stdout/stderr to these; libstdc++ references
 * them (debug.o, ios_init.o, vterminate.o).  Same FILE* sentinels. */
FILE *__stdinp = &input_stream;
FILE *__stdoutp = (FILE *)1;
FILE *__stderrp = (FILE *)2;

/* The M1 adapters return -errno on carry. Translate errors exactly once
 * at the C boundary, including for nonblocking pipes. The call numbers
 * follow XNU's bsd/kern/syscalls.master. */
extern long bsd_call(int number, ...);
extern long bsd_call6(int number, ...);
extern long sys_fork(void);
extern long sys_pipe(int *fds);
extern void _exit(int code);

static long checked(long result)
{
    if (result >= 0) return result;
    errno = -result;
    return -1;
}

long read(int fd, void *buf, size_t n) { return checked(bsd_call(3, fd, buf, n)); }
long write(int fd, const void *buf, size_t n)
{
    return checked(bsd_call(4, fd, buf, n));
}
int open(const char *path, int flags, int mode)
{
    return checked(bsd_call(5, path, flags, mode));
}
int close(int fd) { return checked(bsd_call(6, fd)); }
int mknod(const char *path, int mode, int dev)
{
    return checked(bsd_call(14, path, mode, dev));
}
int fcntl(int fd, int cmd, long arg) { return checked(bsd_call(92, fd, cmd, arg)); }
long lseek(int fd, long off, int whence)
{
    return checked(bsd_call(199, fd, off, whence));
}
int unlink(const char *path);

void *mmap(void *addr, size_t len, int prot, int flags, int fd, long off)
{
    return (void *)checked(bsd_call6(197, addr, len, prot, flags, fd, off));
}
int munmap(void *addr, size_t len) { return checked(bsd_call(73, addr, len)); }
int mprotect(void *addr, size_t len, int prot)
{
    return checked(bsd_call(74, addr, len, prot));
}
int sysctl(int *name, unsigned len, void *old, size_t *n, void *value, size_t size)
{
    return checked(bsd_call6(202, name, len, old, n, value, size));
}

void *memcpy(void *d, const void *s, size_t n);
void *memmove(void *d, const void *s, size_t n);
void *memset(void *d, int c, size_t n);
double __floatundidf(unsigned long x);
double __floatdidf(long x);
long double __floatundixf(unsigned long x);
unsigned long __fixunsdfdi(double x);
long __fixdfdi(double x);
unsigned long __fixunsxfdi(long double x);

/* Mes headers use the descriptor itself for the three standard streams.
 * The installed headers use Darwin's __stdinp, __stdoutp and __stderrp. */
static long file_handle(FILE *f) { return f == &input_stream ? 0 : (long)f; }

static long file_fd(FILE *f)
{
    long v = file_handle(f);
    return v <= 2 ? v : v - 3;
}

/* GCC's fixincludes starts a helper shell and registers close_server
 * with atexit. Run callbacks in reverse order before flushing streams.
 * A callback may itself register another callback. */
struct exit_handler
{
    void (*run)(void);
    struct exit_handler *next;
};

static struct exit_handler *exit_handlers;

int fflush(FILE *f);
void exit(int code)
{
    while (exit_handlers)
    {
        struct exit_handler *handler = exit_handlers;
        exit_handlers = handler->next;
        handler->run();
    }
    fflush(0);
    _exit(code);
}
void abort(void) { _exit(1); }
void __assert_fail(const char *a, const char *b, unsigned int c, const char *d)
{
    write(2, "assert\n", 7);
    _exit(1);
}

enum __va_arg_type
{
    __va_gen_reg,
    __va_float_reg,
    __va_stack
};
typedef struct
{
    unsigned int gp_offset;
    unsigned int fp_offset;
    union
    {
        unsigned int overflow_offset;
        char *overflow_arg_area;
    };
    char *reg_save_area;
} __va_list_struct;

void __va_start(__va_list_struct *ap, void *fp)
{
    memset(ap, 0, sizeof(__va_list_struct));
    *ap = *(__va_list_struct *)((char *)fp - 16);
    ap->overflow_arg_area = (char *)fp + ap->overflow_offset;
    ap->reg_save_area = (char *)fp - 192;
}

void *__va_arg(__va_list_struct *ap, enum __va_arg_type arg_type, int size, int align)
{
    size = (size + 7) & ~7;
    align = (align + 7) & ~7;
    if (arg_type == __va_gen_reg && ap->gp_offset + size <= 48)
    {
        ap->gp_offset += size;
        return ap->reg_save_area + ap->gp_offset - size;
    }
    if (arg_type == __va_float_reg && ap->fp_offset < 176)
    {
        ap->fp_offset += 16;
        return ap->reg_save_area + ap->fp_offset - 16;
    }
    ap->overflow_arg_area =
        (char *)(((unsigned long)(ap->overflow_arg_area + align - 1)) & -align);
    ap->overflow_arg_area += size;
    return ap->overflow_arg_area - size;
}

/* Most allocations are tokens and small strings. The shell and Make
 * reuse the same sizes throughout a build. A free list for each multiple
 * of 16 keeps the common case constant-time. Larger objects live until
 * process exit, as do the pages backing the free lists. */
struct allocation
{
    union
    {
        size_t size;
        struct allocation *next;
    } payload;
    size_t capacity;
};

enum
{
    CHUNK_SIZE = 16 * 1024 * 1024,
    RECYCLE_LIMIT = 4096
};
static struct allocation *available[1 + RECYCLE_LIMIT / 16];
static char *next_free;
static size_t remaining;

static void *out_of_memory(void)
{
    errno = 12; /* ENOMEM */
    return 0;
}

static size_t aligned_size(size_t n)
{
    /* Leave room for the header and for rounding to a multiple of 16.
     * Pointer differences within an allocation must fit a signed long. */
    if (n > ((size_t)-1 >> 1) - sizeof(struct allocation) - 15) return 0;
    return (n + 15) & ~(size_t)15;
}

static void *allocate(size_t n, int zero)
{
    size_t capacity = aligned_size(n);
    if (n && !capacity) return out_of_memory();
    struct allocation *block;
    if (capacity <= RECYCLE_LIMIT && (block = available[capacity / 16]))
    {
        available[capacity / 16] = block->payload.next;
        if (zero) memset(block + 1, 0, n);
    }
    else
    {
        size_t need = sizeof(struct allocation) + capacity;
        if (need > remaining)
        {
            size_t chunk = need > CHUNK_SIZE ? need : CHUNK_SIZE;
            /* Anonymous mappings already contain zeroes. */
            char *base = mmap(0, chunk, 3, 0x1002, -1, 0);
            if ((long)base < 0) return out_of_memory();
            next_free = base;
            remaining = chunk;
        }
        block = (struct allocation *)next_free;
        next_free += need;
        remaining -= need;
        block->capacity = capacity;
    }
    block->payload.size = n;
    return block + 1;
}

void *malloc(size_t n) { return allocate(n, 0); }

void free(void *p)
{
    if (!p) return;
    struct allocation *block = (struct allocation *)p - 1;
    if (block->capacity > RECYCLE_LIMIT) return;
    size_t index = block->capacity / 16;
    block->payload.next = available[index];
    available[index] = block;
}

void *calloc(size_t count, size_t size)
{
    if (size && count > (size_t)-1 / size) return out_of_memory();
    return allocate(count * size, 1);
}

void *realloc(void *p, size_t n)
{
    if (!p) return malloc(n);
    struct allocation *block = (struct allocation *)p - 1;
    if (n > block->capacity)
    {
        size_t capacity = aligned_size(n);
        if (!capacity) return out_of_memory();
        size_t extra = capacity - block->capacity;
        /* A growing array at the end of this mapping need not move. */
        if ((char *)p + block->capacity != next_free || extra > remaining)
        {
            void *copy = malloc(n);
            if (copy)
            {
                memcpy(copy, p, block->payload.size);
                free(p);
            }
            return copy;
        }
        next_free += extra;
        remaining -= extra;
        block->capacity = capacity;
    }
    block->payload.size = n;
    return p;
}

int memcmp(const void *, const void *, size_t);
void *memchr(const void *, int, size_t);

void *bsearch(const void *key, const void *base, size_t n, size_t size,
              int (*cmp)(const void *, const void *))
{
    const char *b = base;
    while (n)
    {
        size_t mid = n / 2;
        const void *p = b + mid * size;
        int c = cmp(key, p);
        if (c == 0) return (void *)p;
        if (c > 0)
        {
            b = (const char *)p + size;
            n -= mid + 1;
        }
        else
            n = mid;
    }
    return 0;
}
size_t strlen(const char *s)
{
    const char *p = s;
    while (*p)
        p++;
    return p - s;
}
char *strcpy(char *d, const char *s)
{
    char *r = d;
    while ((*d++ = *s++))
        ;
    return r;
}
char *strcat(char *d, const char *s)
{
    char *r = d;
    while (*d)
        d++;
    while ((*d++ = *s++))
        ;
    return r;
}
char *strncat(char *d, const char *s, size_t n)
{
    char *r = d;
    while (*d)
        d++;
    while (n && *s)
    {
        *d++ = *s++;
        n--;
    }
    *d = 0;
    return r;
}
int strcmp(const char *a, const char *b)
{
    while (*a && *a == *b)
    {
        a++;
        b++;
    }
    return *(unsigned char *)a - *(unsigned char *)b;
}
int strncmp(const char *a, const char *b, size_t n)
{
    while (n && *a && *a == *b)
    {
        a++;
        b++;
        n--;
    }
    return n ? *(unsigned char *)a - *(unsigned char *)b : 0;
}
char *strncpy(char *d, const char *s, size_t n)
{
    char *r = d;
    while (n && *s)
    {
        *d++ = *s++;
        n--;
    }
    while (n--)
        *d++ = 0;
    return r;
}
char *strchr(const char *s, int c)
{
    while (*s)
    {
        if (*s == c) return (char *)s;
        s++;
    }
    return c ? 0 : (char *)s;
}
char *strrchr(const char *s, int c)
{
    const char *r = 0;
    do
    {
        if (*s == c) r = s;
    } while (*s++);
    return (char *)r;
}
char *strpbrk(const char *s, const char *accept)
{
    while (*s)
    {
        const char *a = accept;
        while (*a)
        {
            if (*s == *a++) return (char *)s;
        }
        s++;
    }
    return 0;
}
size_t strspn(const char *s, const char *accept)
{
    size_t n = 0;
    while (s[n])
    {
        const char *a = accept;
        int ok = 0;
        while (*a)
            if (s[n] == *a++)
            {
                ok = 1;
                break;
            }
        if (!ok) return n;
        n++;
    }
    return n;
}
size_t strcspn(const char *s, const char *reject)
{
    size_t n = 0;
    while (s[n])
    {
        const char *r = reject;
        while (*r)
            if (s[n] == *r++) return n;
        n++;
    }
    return n;
}
char *strtok(char *s, const char *delim)
{
    static char *save;
    char *end;
    if (!s) s = save;
    if (!s) return 0;
    s += strspn(s, delim);
    if (!*s)
    {
        save = 0;
        return 0;
    }
    end = s + strcspn(s, delim);
    if (*end)
    {
        *end = 0;
        save = end + 1;
    }
    else
        save = 0;
    return s;
}
char *strstr(const char *h, const char *n)
{
    size_t l = strlen(n);
    if (!l) return (char *)h;
    while (*h)
    {
        if (!memcmp(h, n, l)) return (char *)h;
        h++;
    }
    return 0;
}
char *strdup(const char *s)
{
    size_t n = strlen(s) + 1;
    char *d = malloc(n);
    if (d) memcpy(d, s, n);
    return d;
}
char *strerror(int e) { return "error"; }
int bcmp(const void *a, const void *b, unsigned long n) { return memcmp(a, b, n); }
void bcopy(const void *s, void *d, unsigned long n) { memmove(d, s, n); }
void bzero(void *d, unsigned long n) { memset(d, 0, n); }
char *index(const char *s, int c) { return strchr(s, c); }
char *rindex(const char *s, int c) { return strrchr(s, c); }

int isalpha(int c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
int isdigit(int c) { return c >= '0' && c <= '9'; }
int isalnum(int c) { return isalpha(c) || isdigit(c); }
int islower(int c) { return c >= 'a' && c <= 'z'; }
int isspace(int c)
{
    return c == ' ' || c == '\n' || c == '\t' || c == '\r' || c == '\f' || c == '\v';
}
int isupper(int c) { return c >= 'A' && c <= 'Z'; }
int isxdigit(int c)
{
    return isdigit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}
int iscntrl(int c) { return (c >= 0 && c < 32) || c == 127; }
int isprint(int c) { return c >= 32 && c < 127; }
int isgraph(int c) { return c > ' ' && c < 127; }
int ispunct(int c) { return isgraph(c) && !isalnum(c); }
int isascii(int c) { return (c & ~0x7f) == 0; }
int tolower(int c) { return isupper(c) ? c - 'A' + 'a' : c; }
int toupper(int c) { return islower(c) ? c - 'a' + 'A' : c; }
int strcasecmp(const char *a, const char *b)
{
    while (*a && tolower(*a) == tolower(*b))
    {
        a++;
        b++;
    }
    return tolower(*(unsigned char *)a) - tolower(*(unsigned char *)b);
}
int strncasecmp(const char *a, const char *b, unsigned long n)
{
    while (n && *a && tolower(*a) == tolower(*b))
    {
        a++;
        b++;
        n--;
    }
    return n ? tolower(*(unsigned char *)a) - tolower(*(unsigned char *)b) : 0;
}

long strtol(const char *s, char **e, int base)
{
    long neg = 0, v = 0;
    if (*s == '-')
    {
        neg = 1;
        s++;
    }
    else if (*s == '+')
    {
        s++;
    }
    if ((base == 0 || base == 16) && s[0] == '0' && (s[1] == 'x' || s[1] == 'X'))
    {
        base = 16;
        s += 2;
    }
    else if (base == 0 && s[0] == '0')
    {
        base = 8;
    }
    else if (base == 0)
    {
        base = 10;
    }
    while ((*s >= '0' && *s <= '9') || (*s >= 'a' && *s <= 'f') ||
           (*s >= 'A' && *s <= 'F'))
    {
        int d = (*s <= '9') ? *s - '0' : ((*s <= 'F') ? *s - 'A' + 10 : *s - 'a' + 10);
        if (d >= base) break;
        v = v * base + d;
        s++;
    }
    if (e) *e = (char *)s;
    return neg ? -v : v;
}
unsigned long strtoul(const char *s, char **e, int b)
{
    return (unsigned long)strtol(s, e, b);
}
long long strtoll(const char *s, char **e, int b) { return (long long)strtol(s, e, b); }
unsigned long long strtoull(const char *s, char **e, int b)
{
    return (unsigned long long)strtoul(s, e, b);
}
int atoi(const char *s) { return (int)strtol(s, 0, 10); }
long atol(const char *s) { return strtol(s, 0, 10); }
long long atoll(const char *s) { return strtoll(s, 0, 10); }
int abs(int x) { return x < 0 ? -x : x; }
int ffs(int x)
{
    int i;
    if (x == 0) return 0;
    for (i = 1; !(x & 1); i++)
        x = (int)((unsigned)x >> 1);
    return i;
}
int ffsl(long x)
{
    int i;
    if (x == 0) return 0;
    for (i = 1; !(x & 1); i++)
        x = (long)((unsigned long)x >> 1);
    return i;
}
int ffsll(long long x)
{
    int i;
    if (x == 0) return 0;
    for (i = 1; !(x & 1); i++)
        x = (long long)((unsigned long long)x >> 1);
    return i;
}
long labs(long x) { return x < 0 ? -x : x; }
long long llabs(long long x) { return x < 0 ? -x : x; }
void qsort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *))
{
    char *b = base, *tmp;
    size_t gap, i, j;
    if (!base || n < 2 || !size || !cmp) return;
    tmp = malloc(size);
    if (!tmp) return;
    for (gap = n / 2; gap; gap /= 2)
    {
        for (i = gap; i < n; i++)
        {
            memcpy(tmp, b + i * size, size);
            j = i;
            while (j >= gap && cmp(b + (j - gap) * size, tmp) > 0)
            {
                memcpy(b + j * size, b + (j - gap) * size, size);
                j -= gap;
            }
            memcpy(b + j * size, tmp, size);
        }
    }
    free(tmp);
}

static int append_char(char *b, size_t n, size_t *pos, int c)
{
    if (*pos + 1 < n) b[*pos] = c;
    (*pos)++;
    return 1;
}
static int append_repeat(char *b, size_t n, size_t *pos, int c, int count)
{
    int done = 0;
    while (done < count)
    {
        append_char(b, n, pos, c);
        done++;
    }
    return done;
}
static int append_strn(char *b, size_t n, size_t *pos, const char *s, int max)
{
    int count = 0;
    if (!s) s = "(null)";
    if ((unsigned long)s < 4096) s = "(bad)";
    while (*s && (max < 0 || count < max))
    {
        append_char(b, n, pos, *s++);
        count++;
    }
    return count;
}
static int append_str(char *b, size_t n, size_t *pos, const char *s)
{
    return append_strn(b, n, pos, s, -1);
}
static int append_num_raw(char *b, size_t n, size_t *pos, unsigned long x, int base,
                          int upper)
{
    char tmp[32];
    int i = 0, count = 0;
    do
    {
        int d = x % base;
        tmp[i++] = d < 10 ? '0' + d : (upper ? 'A' : 'a') + d - 10;
        x /= base;
    } while (x);
    while (i--)
    {
        append_char(b, n, pos, tmp[i]);
        count++;
    }
    return count;
}
/* For binary64 x = m * 2^-k, the integer m * 5^k
 * has at most 767 decimal digits. Keep the digits in reverse order so
 * rounding can carry into the integer part, including at precision zero. */
static int append_double(char *b, size_t n, size_t *pos, double v, int spec,
                         int precision, int alt, int sign, int *trailing, int *suffix)
{
    union
    {
        unsigned long bits;
        double value;
    } u;
    unsigned long m;
    unsigned char digits[800];
    int exp, frac, used = 0, i, j, k, low, round;
    int upper = spec >= 'A' && spec <= 'Z';
    int mode = upper ? spec + ('a' - 'A') : spec;
    int exponent, scientific;
    u.value = v;
    m = u.bits & 0xfffffffffffffUL;
    exp = (u.bits >> 52) & 2047;
    if (u.bits >> 63) sign = '-';
    if (exp == 2047 && m) sign = 0;
    if (sign) append_char(b, n, pos, sign);
    if (exp == 2047)
    {
        append_str(b, n, pos, m ? (upper ? "NAN" : "nan") : (upper ? "INF" : "inf"));
        return *pos;
    }
    if (exp) m |= 1UL << 52;
    exp = m ? (exp ? exp : 1) - 1075 : 0;
    while (exp < 0 && !(m & 1))
    {
        m >>= 1;
        ++exp;
    }
    do
    {
        digits[used++] = m % 10;
        m /= 10;
    } while (m);
    frac = exp < 0 ? -exp : 0;
    for (k = 0; k < (frac ? frac : exp); ++k)
    {
        int carry = 0;
        for (i = 0; i < used; ++i)
        {
            int d = digits[i] * (frac ? 5 : 2) + carry;
            digits[i] = d % 10;
            carry = d / 10;
        }
        if (carry) digits[used++] = carry;
    }
    if (precision < 0) precision = 6;
    if (mode == 'g' && !precision) precision = 1;
    /* No binary64 fraction needs more than 1074 decimal places. Extra
     * padding belongs just before the exponent, outside the work buffer. */
    if (precision > 1074)
    {
        if (mode != 'g' || alt) *trailing = precision - 1074;
        precision = 1074;
    }
    /* Round ties to even. %f counts places after the point, %e counts
     * places after its leading digit and %g counts all significant digits. */
    low = (mode == 'f' ? frac : used - (mode == 'e')) - precision;
    if (low > 0 && low <= used)
    {
        round = digits[low - 1];
        if (round == 5)
        {
            for (j = low - 2; j >= 0 && !digits[j]; --j)
            {
            }
            if (j >= 0 || (low < used && (digits[low] & 1))) ++round;
        }
        if (round > 5)
        {
            i = low;
            while (i < used && digits[i] == 9)
                digits[i++] = 0;
            if (i < used)
                ++digits[i];
            else
                digits[used++] = 1;
        }
    }
    /* A carry can change the exponent, and therefore the notation for %g. */
    exponent = used - frac - 1;
    scientific =
        mode == 'e' || (mode == 'g' && (exponent < -4 || exponent >= precision));
    if (scientific) frac = used - 1;
    if (mode == 'g')
    {
        low = used - precision;
        if (!alt)
        {
            if (low < 0) low = 0;
            while (low < frac && digits[low] == 0)
                ++low;
        }
    }
    else
        low = frac - precision;
    if (used <= frac) append_char(b, n, pos, '0');
    for (i = used - 1; i >= frac; --i)
        append_char(b, n, pos, '0' + digits[i]);
    if (low < frac || alt) append_char(b, n, pos, '.');
    for (i = frac - 1; i >= low; --i)
        append_char(b, n, pos, i < 0 || i >= used ? '0' : '0' + digits[i]);
    if (scientific)
    {
        int start = *pos;
        append_char(b, n, pos, upper ? 'E' : 'e');
        append_char(b, n, pos, exponent < 0 ? '-' : '+');
        if (exponent < 0) exponent = -exponent;
        if (exponent < 10) append_char(b, n, pos, '0');
        append_num_raw(b, n, pos, exponent, 10, 0);
        *suffix = *pos - start;
    }
    return *pos;
}
static int floating_spec(int c)
{
    return c == 'f' || c == 'F' || c == 'e' || c == 'E' || c == 'g' || c == 'G';
}
static long next_va_long(__va_list_struct *ap)
{
    return *(long *)__va_arg(ap, __va_gen_reg, 8, 8);
}
static double next_va_double(__va_list_struct *ap)
{
    return *(double *)__va_arg(ap, __va_float_reg, 8, 8);
}
static int append_formatted(char *b, size_t n, size_t *pos, int left, int zero, int alt,
                            int width, int precision, int spec, int plus, long value,
                            double dbl)
{
    char tmp[1400];
    size_t tmp_pos = 0;
    int len, pad, prefix = 0, trailing = 0, suffix = 0;
    if (spec == 's')
    {
        const char *s = (char *)value;
        int count = 0;
        if (!s) s = "(null)";
        if ((unsigned long)s < 4096) s = "(bad)";
        while (s[count] && (precision < 0 || count < precision))
            count++;
        if (width < 0)
        {
            left = 1;
            width = -width;
        }
        pad = width > count ? width - count : 0;
        if (!left) append_repeat(b, n, pos, zero ? '0' : ' ', pad);
        append_strn(b, n, pos, s, count);
        if (left) append_repeat(b, n, pos, ' ', pad);
        return count + pad;
    }
    else if (spec == 'c')
        len = append_char(tmp, sizeof(tmp), &tmp_pos, value);
    else if (floating_spec(spec))
    {
        len = append_double(tmp, sizeof(tmp), &tmp_pos, dbl, spec, precision, alt, plus,
                            &trailing, &suffix);
        if (tmp[0] == '-' || tmp[0] == '+' || tmp[0] == ' ') prefix = 1;
        if (!isdigit(tmp[prefix])) zero = 0;
    }
    else if (spec == 'd' || spec == 'i')
    {
        unsigned long x = value;
        if (value < 0)
        {
            plus = '-';
            x = -x;
        }
        if (plus) prefix = append_char(tmp, sizeof(tmp), &tmp_pos, plus);
        len = prefix + append_num_raw(tmp, sizeof(tmp), &tmp_pos, x, 10, 0);
    }
    else if (spec == 'u')
        len = append_num_raw(tmp, sizeof(tmp), &tmp_pos, (unsigned long)value, 10, 0);
    /* Read the final length only after append_num_raw updates tmp_pos.
       Combining both in one addition makes padding depend on operand order. */
    else if (spec == 'o')
    {
        if (alt && value != 0) append_char(tmp, sizeof(tmp), &tmp_pos, '0');
        append_num_raw(tmp, sizeof(tmp), &tmp_pos, (unsigned long)value, 8, 0);
        len = tmp_pos;
    }
    else if (spec == 'X')
    {
        if (alt && value != 0)
        {
            append_str(tmp, sizeof(tmp), &tmp_pos, "0X");
            prefix = 2;
        }
        append_num_raw(tmp, sizeof(tmp), &tmp_pos, (unsigned long)value, 16, 1);
        len = tmp_pos;
    }
    else
    {
        if ((alt && value != 0) || spec == 'p')
        {
            append_str(tmp, sizeof(tmp), &tmp_pos, "0x");
            prefix = 2;
        }
        append_num_raw(tmp, sizeof(tmp), &tmp_pos, (unsigned long)value, 16, 0);
        len = tmp_pos;
    }
    tmp[tmp_pos < sizeof(tmp) ? tmp_pos : sizeof(tmp) - 1] = 0;
    if (width < 0)
    {
        left = 1;
        width = -width;
    }
    pad = width > len + trailing ? width - len - trailing : 0;
    /* Emit padding between a sign or radix prefix and the digits. */
    if (!left && !zero) append_repeat(b, n, pos, ' ', pad);
    append_strn(b, n, pos, tmp, prefix);
    if (!left && zero) append_repeat(b, n, pos, '0', pad);
    append_strn(b, n, pos, tmp + prefix, len - prefix - suffix);
    append_repeat(b, n, pos, '0', trailing);
    if (suffix) append_strn(b, n, pos, tmp + len - suffix, suffix);
    if (left) append_repeat(b, n, pos, ' ', pad);
    return len + trailing + pad;
}
static int format_buffer_va(char *b, size_t n, const char *fmt, __va_list_struct *ap)
{
    size_t pos = 0;
    while (*fmt)
    {
        int left = 0, zero = 0, alt = 0, plus = 0, width = 0;
        int precision = -1, spec, longflag = 0;
        long value;
        if (*fmt != '%')
        {
            append_char(b, n, &pos, *fmt++);
            continue;
        }
        fmt++;
        while (*fmt == '-' || *fmt == '+' || *fmt == ' ' || *fmt == '#' || *fmt == '0')
        {
            if (*fmt == '-') left = 1;
            if (*fmt == '0') zero = 1;
            if (*fmt == '#') alt = 1;
            if (*fmt == '+' || (*fmt == ' ' && !plus)) plus = *fmt;
            fmt++;
        }
        if (*fmt == '*')
        {
            width = (int)next_va_long(ap);
            fmt++;
        }
        else
            while (*fmt >= '0' && *fmt <= '9')
            {
                width = width * 10 + *fmt - '0';
                fmt++;
            }
        if (*fmt == '.')
        {
            precision = 0;
            fmt++;
            if (*fmt == '*')
            {
                precision = (int)next_va_long(ap);
                fmt++;
            }
            else
                while (*fmt >= '0' && *fmt <= '9')
                {
                    precision = precision * 10 + *fmt - '0';
                    fmt++;
                }
        }
        while (*fmt == 'h' || *fmt == 'l' || *fmt == 'L' || *fmt == 'z' ||
               *fmt == 't' || *fmt == 'j')
        {
            if (*fmt == 'l' || *fmt == 'L' || *fmt == 'z' || *fmt == 't' || *fmt == 'j')
                longflag = 1;
            fmt++;
        }
        spec = *fmt;
        if (spec == '%')
            append_char(b, n, &pos, '%');
        else if (floating_spec(spec))
            append_formatted(b, n, &pos, left, zero, alt, width, precision, spec, plus,
                             0, next_va_double(ap));
        else if (spec == 's' || spec == 'p')
            append_formatted(b, n, &pos, left, zero, alt, width, precision, spec, plus,
                             next_va_long(ap), 0.0);
        else if (spec == 'd' || spec == 'i')
        {
            value = next_va_long(ap);
            if (!longflag) value = (int)value;
            append_formatted(b, n, &pos, left, zero, alt, width, precision, spec, plus,
                             value, 0.0);
        }
        else if (spec == 'u' || spec == 'x' || spec == 'X' || spec == 'o')
        {
            value = next_va_long(ap);
            if (!longflag) value = (unsigned int)value;
            append_formatted(b, n, &pos, left, zero, alt, width, precision, spec, plus,
                             value, 0.0);
        }
        else if (spec == 'c')
            append_formatted(b, n, &pos, left, zero, alt, width, precision, spec, plus,
                             (int)next_va_long(ap), 0.0);
        else
            append_char(b, n, &pos, spec);
        if (*fmt) fmt++;
    }
    if (n) b[pos < n ? pos : n - 1] = 0;
    return pos;
}

/* FILE handles encode descriptors, with 0, 1 and 2 reserved for stdio.
 * Keep the indicators separately. Make's stdin reader tests both after
 * every short read. An empty pipe and an I/O error are different cases. */
/* Buffer sequential files. Pipes and standard streams may share a
 * descriptor with another process, so only buffer them on request. */
enum
{
    DIRECT,
    INPUT,
    OUTPUT
};
enum
{
    UNBUFFERED,
    LINE_BUFFERED,
    FULLY_BUFFERED
};
enum
{
    BLOCK_SIZE = 8192
};

struct stream_state
{
    int direction;
    unsigned char *storage; /* retained across opens of this descriptor */
    unsigned char *block;   /* active buffer, possibly owned by the caller */
    size_t size;
    size_t next;  /* bytes consumed on input or pending on output */
    size_t limit; /* number of valid bytes on input */
    int eof;
    int error;
    int pushback; /* zero is empty, otherwise one plus the byte */
};

static struct stream_state standard[3] = {{INPUT}, {OUTPUT}, {OUTPUT}};
static struct stream_state *opened;
static size_t capacity;

static struct stream_state *state(FILE *f)
{
    long handle = file_handle(f);
    if (handle < 3) return standard + handle;
    return opened + file_fd(f);
}

FILE *fdopen(int fd, const char *mode)
{
    if (fd < 0)
    {
        errno = 9; /* EBADF */
        return 0;
    }
    if ((size_t)fd >= capacity)
    {
        size_t count = 2 * (size_t)fd + 16;
        struct stream_state *next = realloc(opened, count * sizeof(*next));
        if (!next)
        {
            errno = 12; /* ENOMEM */
            return 0;
        }
        memset(next + capacity, 0, (count - capacity) * sizeof(*next));
        opened = next;
        capacity = count;
    }
    /* The bump allocator cannot reclaim storage. Reuse this descriptor's
     * block across all the headers the compiler opens in sequence. */
    struct stream_state *s = &opened[fd];
    unsigned char *storage = s->storage;
    memset(s, 0, sizeof(*s));
    s->storage = storage;
    if (!strchr(mode, '+')) s->direction = *mode == 'r' ? INPUT : OUTPUT;
    return (FILE *)((long)fd + 3);
}

/* As in stdio.h, the buffer must be selected before the first I/O.
 * Direct writes also make each completed line visible in line mode. */
int setvbuf(FILE *f, char *buffer, int mode, size_t size)
{
    struct stream_state *s = state(f);
    if (s->next || s->limit || s->pushback) return -1;
    if (mode == UNBUFFERED || mode == LINE_BUFFERED)
    {
        s->block = 0;
        s->size = 0;
        return 0;
    }
    if (mode != FULLY_BUFFERED || s->direction == DIRECT) return -1;
    if (!buffer)
    {
        if (!s->storage) s->storage = malloc(BLOCK_SIZE);
        if (!s->storage) return -1;
        buffer = (char *)s->storage;
        size = BLOCK_SIZE;
    }
    if (!size) return -1;
    s->block = (unsigned char *)buffer;
    s->size = size;
    return 0;
}

void setbuf(FILE *f, char *buffer)
{
    /* BUFSIZ in the bootstrap stdio.h. */
    setvbuf(f, buffer, buffer ? FULLY_BUFFERED : UNBUFFERED, 1024);
}

FILE *fopen(const char *path, const char *mode)
{
    int flags = 0;
    if (*mode == 'w') flags = 0x601; /* O_WRONLY | O_CREAT | O_TRUNC */
    if (*mode == 'a') flags = 0x209; /* O_WRONLY | O_CREAT | O_APPEND */
    if (strchr(mode, '+')) flags = (flags & ~1) | 2;
    int fd = open(path, flags, 0666);
    if (fd < 0) return 0;
    FILE *f = fdopen(fd, mode);
    if (!f)
    {
        close(fd);
        return 0;
    }
    if (*mode != 'a' && !strchr(mode, '+')) setvbuf(f, 0, FULLY_BUFFERED, 0);
    return f;
}

void clearerr(FILE *f)
{
    struct stream_state *s = state(f);
    s->error = s->eof = 0;
}
int feof(FILE *f) { return state(f)->eof; }
int ferror(FILE *f) { return state(f)->error; }

static void stream_error(FILE *f, int code)
{
    state(f)->error = 1;
    errno = code;
}

size_t fread(void *buf, size_t size, size_t count, FILE *f)
{
    if (!size || !count) return 0;
    struct stream_state *s = state(f);
    if (s->eof) return 0;
    if (count > (size_t)-1 / size)
    {
        stream_error(f, 22); /* EINVAL */
        return 0;
    }

    unsigned char *p = buf;
    size_t total = size * count, done = 0;
    if (s->pushback)
    {
        p[done++] = s->pushback - 1;
        s->pushback = 0;
    }
    while (done < total)
    {
        size_t wanted = total - done;
        if (s->next < s->limit)
        {
            size_t available = s->limit - s->next;
            size_t take = wanted < available ? wanted : available;
            memcpy(p + done, s->block + s->next, take);
            s->next += take;
            done += take;
            continue;
        }
        /* Large reads go straight into the caller's storage. */
        int fill = s->direction == INPUT && wanted < s->size;
        long n = fill ? read(file_fd(f), s->block, s->size)
                      : read(file_fd(f), p + done, wanted);
        if (n < 0 && errno == 4) continue; /* EINTR */
        if (n < 0)
        {
            stream_error(f, errno);
            break;
        }
        if (!n)
        {
            s->eof = 1;
            break;
        }
        if (fill)
        {
            s->next = 0;
            s->limit = n;
        }
        else
            done += n;
    }
    return done / size;
}

static size_t write_bytes(FILE *f, const unsigned char *p, size_t total)
{
    size_t done = 0;
    while (done < total)
    {
        long n = write(file_fd(f), p + done, total - done);
        if (n < 0 && errno == 4) continue; /* EINTR */
        if (n <= 0)
        {
            stream_error(f, n ? errno : 5); /* EIO */
            break;
        }
        done += n;
    }
    return done;
}

static int flush_output(FILE *f)
{
    struct stream_state *s = state(f);
    if (s->direction != OUTPUT || !s->next) return 0;
    size_t written = write_bytes(f, s->block, s->next);
    s->next -= written;
    if (!s->next) return 0;
    memmove(s->block, s->block + written, s->next);
    return -1;
}

size_t fwrite(const void *buf, size_t size, size_t count, FILE *f)
{
    if (!size || !count) return 0;
    if (count > (size_t)-1 / size)
    {
        stream_error(f, 22);
        return 0;
    }
    struct stream_state *s = state(f);
    size_t total = size * count;
    if (s->direction == OUTPUT && s->block)
    {
        if (total > s->size - s->next && flush_output(f)) return 0;
        if (total < s->size)
        {
            memcpy(s->block + s->next, buf, total);
            s->next += total;
            return count;
        }
    }
    return write_bytes(f, buf, total) / size;
}

int ungetc(int c, FILE *f)
{
    struct stream_state *s = state(f);
    if (c < 0 || s->pushback) return -1;
    s->pushback = (unsigned char)c + 1;
    s->eof = 0;
    return (unsigned char)c;
}

int getc(FILE *f)
{
    struct stream_state *s = state(f);
    if (!s->pushback && s->next < s->limit) return s->block[s->next++];
    unsigned char ch;
    return fread(&ch, 1, 1, f) == 1 ? ch : -1;
}

/* The kernel offset is ahead of unread input and behind unwritten output. */
static long adjustment(struct stream_state *s)
{
    return (long)s->next - (long)s->limit - (s->pushback != 0);
}

int fseek(FILE *f, long offset, int whence)
{
    struct stream_state *s = state(f);
    if (flush_output(f)) return -1;
    if (whence == 1) offset += adjustment(s);
    long pos = lseek(file_fd(f), offset, whence);
    if (pos < 0) return -1;
    s->next = s->limit = 0;
    s->eof = s->pushback = 0;
    return 0;
}

long ftell(FILE *f)
{
    long pos = lseek(file_fd(f), 0, 1);
    if (pos < 0) return -1;
    return pos + adjustment(state(f));
}

/* C-locale streams have no multibyte state. Saving a position needs
 * only the logical offset, adjusted for buffered data and pushback. */
int fgetpos(FILE *f, long *pos)
{
    long offset = ftell(f);
    if (offset < 0) return -1;
    *pos = offset;
    return 0;
}
int fsetpos(FILE *f, const long *pos) { return fseek(f, *pos, 0); }

void rewind(FILE *f)
{
    fseek(f, 0, 0);
    clearerr(f);
}

int vfprintf(FILE *f, const char *fmt, void *args)
{
    char small[4096], *buf = small;
    __va_list_struct *ap = args, saved = *ap;
    int n = format_buffer_va(buf, sizeof(small), fmt, ap);
    if (n < 0) return -1;
    if (n >= sizeof(small))
    {
        buf = malloc((size_t)n + 1);
        if (!buf || format_buffer_va(buf, (size_t)n + 1, fmt, &saved) != n) return -1;
    }
    return fwrite(buf, 1, n, f) == (size_t)n ? n : -1;
}
int printf(const char *fmt, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return vfprintf(stdout, fmt, &ap);
}
int fprintf(FILE *f, const char *fmt, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return vfprintf(f, fmt, &ap);
}
void perror(const char *s)
{
    if (s)
    {
        write(2, s, strlen(s));
        write(2, ": ", 2);
    }
    write(2, "error\n", 6);
}

int fputs(const char *s, FILE *f)
{
    size_t n = strlen(s);
    return fwrite(s, 1, n, f) == n ? 0 : -1;
}

int fputc(int c, FILE *f)
{
    struct stream_state *s = state(f);
    unsigned char ch = c;
    if (s->direction == OUTPUT && s->next < s->size)
    {
        s->block[s->next++] = ch;
        return ch;
    }
    return fwrite(&ch, 1, 1, f) == 1 ? ch : -1;
}
int putc(int c, FILE *f) { return fputc(c, f); }
int putchar(int c) { return fputc(c, stdout); }
int puts(const char *s) { return fputs(s, stdout) < 0 ? -1 : putchar('\n'); }
int fgetc(FILE *f) { return getc(f); }
int getchar(void) { return getc(stdin); }
char *fgets(char *s, int n, FILE *f)
{
    int i = 0, c;
    if (n <= 0) return 0;
    while (i + 1 < n && (c = getc(f)) >= 0)
    {
        s[i++] = c;
        if (c == '\n') break;
    }
    if (i == 0) return 0;
    s[i] = 0;
    return s;
}
int fileno(FILE *f) { return file_fd(f); }
FILE *fopen_unlocked(const char *p, const char *m) { return fopen(p, m); }
int fflush(FILE *f)
{
    if (!f)
    {
        int result = flush_output(stdout);
        if (flush_output(stderr)) result = -1;
        for (size_t fd = 0; fd < capacity; fd++)
        {
            if (flush_output((FILE *)(fd + 3))) result = -1;
        }
        return result;
    }
    struct stream_state *s = state(f);
    if (s->direction == INPUT && adjustment(s)) return fseek(f, 0, 1);
    return flush_output(f);
}

/* Drop unread input or unwritten output without seeking. Shell pipelines
 * can change the descriptor behind a stream, including nonseekable pipes. */
int fpurge(FILE *f)
{
    struct stream_state *s = state(f);
    s->next = s->limit = s->pushback = 0;
    return 0;
}

int fclose(FILE *f)
{
    int result = flush_output(f);
    state(f)->direction = DIRECT;
    return close(file_fd(f)) < 0 ? -1 : result;
}

FILE *freopen(const char *p, const char *m, FILE *f)
{
    fclose(f);
    return fopen(p, m);
}

void clearerr_unlocked(FILE *f) { clearerr(f); }
int feof_unlocked(FILE *f) { return feof(f); }
int ferror_unlocked(FILE *f) { return ferror(f); }
int fflush_unlocked(FILE *f) { return fflush(f); }
int fgetc_unlocked(FILE *f) { return fgetc(f); }
char *fgets_unlocked(char *s, int n, FILE *f) { return fgets(s, n, f); }
int fileno_unlocked(FILE *f) { return fileno(f); }
int fputc_unlocked(int c, FILE *f) { return fputc(c, f); }
int fputs_unlocked(const char *s, FILE *f) { return fputs(s, f); }
size_t fread_unlocked(void *p, size_t z, size_t n, FILE *f)
{
    return fread(p, z, n, f);
}
size_t fwrite_unlocked(const void *p, size_t z, size_t n, FILE *f)
{
    return fwrite(p, z, n, f);
}
int getchar_unlocked(void) { return getchar(); }
int getc_unlocked(FILE *f) { return getc(f); }
int putchar_unlocked(int c) { return putchar(c); }
int putc_unlocked(int c, FILE *f) { return putc(c, f); }
int fseeko(FILE *f, long o, int w) { return fseek(f, o, w); }
FILE *popen(const char *cmd, const char *mode) { return 0; }
int pclose(FILE *f) { return -1; }

static int scan_space(int c)
{
    return c == ' ' || c == '\n' || c == '\t' || c == '\r' || c == '\f' || c == '\v';
}
static int scan_set_has(const char *set, int set_len, int c)
{
    int i;
    for (i = 0; i < set_len; i++)
        if (set[i] == c) return 1;
    return 0;
}
static int scan_fail_result(int matched, int c)
{
    return c < 0 && matched == 0 ? -1 : matched;
}
static int scan_digit_value(int ch)
{
    if (ch >= '0' && ch <= '9') return ch - '0';
    if (ch >= 'a' && ch <= 'f') return ch - 'a' + 10;
    if (ch >= 'A' && ch <= 'F') return ch - 'A' + 10;
    return -1;
}
static int scan_int_file(FILE *f, int spec, int width, int *last_ch, long *out)
{
    int ch, neg = 0, digits = 0, base = 10, value_digit;
    unsigned long value = 0;
    do
        ch = getc(f);
    while (scan_space(ch));
    if (width > 0 && (ch == '-' || ch == '+'))
    {
        neg = ch == '-';
        width--;
        ch = getc(f);
    }
    if (spec == 'o') base = 8;
    if (spec == 'x' || spec == 'X') base = 16;
    if (spec == 'i')
    {
        base = 10;
        if (width > 0 && ch == '0')
        {
            digits = 1;
            width--;
            ch = getc(f);
            if (width > 0 && (ch == 'x' || ch == 'X'))
            {
                base = 16;
                digits = 0;
                width--;
                ch = getc(f);
            }
            else
            {
                base = 8;
                value = 0;
            }
        }
    }
    while (width > 0 && (value_digit = scan_digit_value(ch)) >= 0 && value_digit < base)
    {
        value = value * base + value_digit;
        digits++;
        width--;
        ch = getc(f);
    }
    if (ch >= 0) ungetc(ch, f);
    *last_ch = ch;
    if (!digits) return 0;
    *out = neg ? -(long)value : (long)value;
    return 1;
}
int fscanf(FILE *f, const char *fmt, long a, long b, long c_arg, long d)
{
    long args[4];
    int ai = 0, matched = 0, ch;
    args[0] = a;
    args[1] = b;
    args[2] = c_arg;
    args[3] = d;
    while (*fmt)
    {
        if (scan_space(*fmt))
        {
            while (scan_space(*fmt))
                fmt++;
            do
                ch = getc(f);
            while (scan_space(ch));
            if (ch >= 0) ungetc(ch, f);
            continue;
        }
        if (*fmt != '%')
        {
            ch = getc(f);
            if (ch != *fmt)
            {
                if (ch >= 0) ungetc(ch, f);
                return scan_fail_result(matched, ch);
            }
            fmt++;
            continue;
        }
        fmt++;
        int suppress = 0, width = 0, count = 0;
        if (*fmt == '*')
        {
            suppress = 1;
            fmt++;
        }
        while (*fmt >= '0' && *fmt <= '9')
        {
            width = width * 10 + *fmt - '0';
            fmt++;
        }
        if (width == 0) width = 0x7fffffff;
        if (*fmt == 's')
        {
            char *out = suppress ? 0 : (char *)args[ai++];
            do
                ch = getc(f);
            while (scan_space(ch));
            while (ch >= 0 && !scan_space(ch) && count < width)
            {
                if (!suppress) out[count] = ch;
                count++;
                ch = getc(f);
            }
            if (ch >= 0) ungetc(ch, f);
            if (count == 0) return scan_fail_result(matched, ch);
            if (!suppress)
            {
                out[count] = 0;
                matched++;
            }
            fmt++;
            continue;
        }
        if (*fmt == 'c')
        {
            char *out = suppress ? 0 : (char *)args[ai++];
            if (width == 0x7fffffff) width = 1;
            while (count < width && (ch = getc(f)) >= 0)
            {
                if (!suppress) out[count] = ch;
                count++;
            }
            if (count == 0) return scan_fail_result(matched, ch);
            if (!suppress) matched++;
            fmt++;
            continue;
        }
        if (*fmt == '[')
        {
            char set[64];
            int set_len = 0, negate = 0;
            fmt++;
            if (*fmt == '^')
            {
                negate = 1;
                fmt++;
            }
            while (*fmt && *fmt != ']')
            {
                if (set_len < (int)sizeof(set)) set[set_len++] = *fmt;
                fmt++;
            }
            if (*fmt == ']') fmt++;
            char *out = suppress ? 0 : (char *)args[ai++];
            ch = getc(f);
            while (ch >= 0 && (scan_set_has(set, set_len, ch) ? !negate : negate) &&
                   count < width)
            {
                if (!suppress) out[count] = ch;
                count++;
                ch = getc(f);
            }
            if (ch >= 0) ungetc(ch, f);
            if (count == 0) return scan_fail_result(matched, ch);
            if (!suppress)
            {
                out[count] = 0;
                matched++;
            }
            continue;
        }
        int long_mod = 0;
        while (*fmt == 'h' || *fmt == 'l' || *fmt == 'L' || *fmt == 'z' ||
               *fmt == 't' || *fmt == 'j')
        {
            if (*fmt == 'l') long_mod = 1;
            fmt++;
        }
        if (*fmt == 'd' || *fmt == 'i' || *fmt == 'u' || *fmt == 'o' || *fmt == 'x' ||
            *fmt == 'X')
        {
            long value = 0;
            if (!scan_int_file(f, *fmt, width, &ch, &value))
                return scan_fail_result(matched, ch);
            if (!suppress)
            {
                if (long_mod)
                    *(long *)args[ai++] = value;
                else
                    *(int *)args[ai++] = (int)value;
                matched++;
            }
            fmt++;
            continue;
        }
        if (*fmt == 'n')
        {
            if (!suppress) *(int *)args[ai++] = 0;
            fmt++;
            continue;
        }
        return matched;
    }
    return matched;
}

int remove(const char *p) { return unlink(p); }
int creat(const char *p, int mode) { return open(p, 0x601, mode); }
struct boot_timespec
{
    long tv_sec;
    long tv_nsec;
};
struct boot_stat
{
    int st_dev;
    unsigned short st_mode;
    unsigned short st_nlink;
    unsigned long long st_ino;
    unsigned int st_uid;
    unsigned int st_gid;
    int st_rdev;
    struct boot_timespec st_atimespec;
    struct boot_timespec st_mtimespec;
    struct boot_timespec st_ctimespec;
    struct boot_timespec st_birthtimespec;
    long st_size;
    long st_blocks;
    int st_blksize;
    unsigned int st_flags;
    unsigned int st_gen;
    int st_lspare;
    long st_qspare[2];
};
struct darwin_stat64
{
    int st_dev;
    unsigned short st_mode;
    unsigned short st_nlink;
    unsigned long st_ino;
    unsigned int st_uid;
    unsigned int st_gid;
    int st_rdev;
    int __pad0;
    long st_atime;
    long st_atimensec;
    long st_mtime;
    long st_mtimensec;
    long st_ctime;
    long st_ctimensec;
    long st_birthtime;
    long st_birthtimensec;
    long st_size;
    long st_blocks;
    int st_blksize;
    unsigned int st_flags;
    unsigned int st_gen;
    int st_lspare;
    long st_qspare[2];
};

static int stat_result(int result) { return checked(result) < 0 ? -1 : 0; }

static int copy_stat_result(int r, void *st, struct darwin_stat64 *k)
{
    struct boot_stat *s = st;
    if (stat_result(r) < 0) return -1;
    if (s)
    {
        memset(s, 0, sizeof(*s));
        s->st_dev = k->st_dev;
        s->st_ino = k->st_ino;
        s->st_mode = k->st_mode;
        s->st_nlink = k->st_nlink;
        s->st_uid = k->st_uid;
        s->st_gid = k->st_gid;
        s->st_rdev = k->st_rdev;
        s->st_atimespec.tv_sec = k->st_atime;
        s->st_atimespec.tv_nsec = k->st_atimensec;
        s->st_mtimespec.tv_sec = k->st_mtime;
        s->st_mtimespec.tv_nsec = k->st_mtimensec;
        s->st_ctimespec.tv_sec = k->st_ctime;
        s->st_ctimespec.tv_nsec = k->st_ctimensec;
        s->st_birthtimespec.tv_sec = k->st_birthtime;
        s->st_birthtimespec.tv_nsec = k->st_birthtimensec;
        s->st_size = k->st_size;
        s->st_blocks = k->st_blocks;
        s->st_blksize = k->st_blksize;
        s->st_flags = k->st_flags;
        s->st_gen = k->st_gen;
        s->st_lspare = k->st_lspare;
        s->st_qspare[0] = k->st_qspare[0];
        s->st_qspare[1] = k->st_qspare[1];
    }
    return 0;
}
int fstat(int fd, void *st)
{
    struct darwin_stat64 k;
    return copy_stat_result(bsd_call(339, fd, &k), st, &k);
}
int stat(const char *p, void *st)
{
    struct darwin_stat64 k;
    return copy_stat_result(bsd_call(338, p, &k), st, &k);
}
int lstat(const char *p, void *st)
{
    struct darwin_stat64 k;
    return copy_stat_result(bsd_call(340, p, &k), st, &k);
}
/* Use the 64-bit filesystem records from sys/mount.h. */
int statfs(const char *path, void *buf) { return checked(bsd_call(345, path, buf)); }
int fstatfs(int fd, void *buf) { return checked(bsd_call(346, fd, buf)); }
int getfsstat(void *buf, int bytes, int flags)
{
    return checked(bsd_call(347, buf, bytes, flags));
}

int link(const char *from, const char *to) { return checked(bsd_call(9, from, to)); }
int unlink(const char *path) { return checked(bsd_call(10, path)); }
int chdir(const char *path) { return checked(bsd_call(12, path)); }
int fchdir(int fd) { return checked(bsd_call(13, fd)); }
int chmod(const char *path, int mode) { return checked(bsd_call(15, path, mode)); }
int chown(const char *path, unsigned uid, unsigned gid)
{
    return checked(bsd_call(16, path, uid, gid));
}
int getpid(void) { return bsd_call(20); }
int getppid(void) { return bsd_call(39); }
int getpgrp(void) { return bsd_call(81); }
int getuid(void) { return bsd_call(24); }
int geteuid(void) { return bsd_call(25); }
int access(const char *path, int mode) { return checked(bsd_call(33, path, mode)); }
int getegid(void) { return bsd_call(43); }
int getgid(void) { return bsd_call(47); }
int setuid(unsigned int uid) { return checked(bsd_call(23, uid)); }
int setgid(unsigned int gid) { return checked(bsd_call(181, gid)); }
int mkfifo(const char *path, int mode) { return checked(bsd_call(132, path, mode)); }
int gethostname(char *name, size_t size)
{
    int key[] = {1, 10}; /* CTL_KERN, KERN_HOSTNAME */
    return sysctl(key, 2, name, &size, 0, 0);
}
int symlink(const char *from, const char *to)
{
    return checked(bsd_call(57, from, to));
}
long readlink(const char *path, char *buf, size_t n)
{
    return checked(bsd_call(58, path, buf, n));
}
int umask(int mask) { return checked(bsd_call(60, mask)); }
int fsync(int fd) { return checked(bsd_call(95, fd)); }
int fchown(int fd, unsigned uid, unsigned gid)
{
    return checked(bsd_call(123, fd, uid, gid));
}
int fchmod(int fd, int mode) { return checked(bsd_call(124, fd, mode)); }
int rename(const char *from, const char *to)
{
    return checked(bsd_call(128, from, to));
}
int mkdir(const char *path, int mode) { return checked(bsd_call(136, path, mode)); }
int rmdir(const char *path) { return checked(bsd_call(137, path)); }
int utimes(const char *path, const void *times)
{
    return checked(bsd_call(138, path, times));
}
int fdatasync(int fd) { return checked(bsd_call(187, fd)); }
int ftruncate(int fd, long length) { return checked(bsd_call(201, fd, length)); }
int lchown(const char *path, unsigned uid, unsigned gid)
{
    return checked(bsd_call(364, path, uid, gid));
}

/* utime stores two seconds. utimes expects two pairs of seconds and
 * microseconds. A null argument requests the current time in both. */
int utime(const char *path, const long *seconds)
{
    if (!seconds) return utimes(path, 0);
    long times[4] = {seconds[0], 0, seconds[1], 0};
    return utimes(path, times);
}

char *getenv(const char *n)
{
    size_t len;
    char **e;
    if (!n || !*n) return 0;
    len = strlen(n);
    for (e = environ; e && *e; e++)
        if (!strncmp(*e, n, len) && (*e)[len] == '=') return *e + len + 1;
    return 0;
}
/* Darwin has no getcwd syscall; recover the path of "." via
   fcntl(F_GETPATH) on a directory fd, like Apple libc does.  GNU Make's
   $(abspath)/$(realpath)/CURDIR depend on this returning a real path. */
char *getcwd(char *b, size_t n)
{
    char cwd_tmp[1024];
    size_t len;
    long fd = open(".", 0, 0);
    if (fd < 0) return 0;
    if (fcntl((int)fd, 50 /* F_GETPATH */, (long)cwd_tmp) < 0)
    {
        close((int)fd);
        return 0;
    }
    close((int)fd);
    len = strlen(cwd_tmp) + 1;
    if (!b)
    {
        b = malloc(len < n ? n : len);
        if (!b) return 0;
    }
    else if (n < len)
    {
        errno = 34; /* ERANGE */
        return 0;
    }
    memcpy(b, cwd_tmp, len);
    return b;
}
char *getwd(char *b) { return getcwd(b, 1024); }
char *getlogin(void) { return 0; }

/* The name only reduces collisions. O_EXCL is what reserves the file. */
int getentropy(void *buffer, size_t length)
{
    return checked(bsd_call(500, buffer, length));
}

/* Both interfaces reserve the name as they create it. Only a collision
 * warrants a retry. Keep other errors from the failing system call. */
static int create_temporary(char *path, int directory)
{
    size_t length = strlen(path);
    if (length < 6 || strcmp(path + length - 6, "XXXXXX"))
    {
        errno = 22;
        return -1;
    }

    for (int attempt = 0; attempt < 256; ++attempt)
    {
        unsigned long value;
        if (getentropy(&value, sizeof(value)) < 0) return -1;
        for (int i = 0; i < 6; ++i)
        {
            path[length - i - 1] = "0123456789abcdefghijklmnopqrstuvwxyz"[value % 36];
            value /= 36;
        }
        /* O_RDWR | O_CREAT | O_EXCL */
        int fd = directory ? mkdir(path, 0700) : open(path, 0xa02, 0600);
        if (fd >= 0 || errno != 17) return fd;
    }
    return -1;
}

int mkstemp(char *path) { return create_temporary(path, 0); }
char *mkdtemp(char *path) { return create_temporary(path, 1) == 0 ? path : 0; }

/* Darwin's ioctl numbers encode direction, record size, group and
 * operation. sys/ttycom.h uses group 't' and a 72-byte struct termios. */
int ioctl(int fd, unsigned long request, void *arg)
{
    return checked(bsd_call(54, fd, request, arg));
}
int tcgetattr(int fd, void *settings)
{
    return ioctl(fd, 0x40487413, settings); /* TIOCGETA */
}
int tcsetattr(int fd, int when, const void *settings)
{
    /* TIOCSETA, TIOCSETAW and TIOCSETAF correspond to the three delays. */
    if (when < 0 || when > 2)
    {
        errno = 22; /* EINVAL */
        return -1;
    }
    return ioctl(fd, 0x80487414UL + when, (void *)settings);
}
int isatty(int fd)
{
    unsigned long settings[9];
    return tcgetattr(fd, settings) == 0;
}
char *ttyname(int fd) { return 0; }
int sleep(unsigned int seconds) { return 0; }
int nanosleep(const void *req, void *rem) { return 0; }
unsigned int alarm(unsigned int seconds) { return 0; }
void *getpwnam(const char *name) { return 0; }
void *getpwuid(unsigned int uid) { return 0; }
void *getgrnam(const char *name) { return 0; }
void *getgrgid(unsigned int gid) { return 0; }
/* getdirentries64 returns variable-length records. Each begins with
 * the same fields as struct dirent in the bootstrap headers. */
struct boot_dirent
{
    unsigned long d_ino;
    unsigned long d_seekoff;
    unsigned short d_reclen;
    unsigned short d_namlen;
    unsigned char d_type;
    char d_name[1024];
};

struct boot_DIR
{
    int fd;
    long base;
    long size;
    long pos;
    char buf[8192];
};

void *opendir(const char *name)
{
    int fd = open(name, 0x01100000, 0); /* O_DIRECTORY | O_CLOEXEC */
    if (fd < 0) return 0;

    struct boot_DIR *d = malloc(sizeof(*d));
    if (!d)
    {
        close(fd);
        errno = 12; /* ENOMEM */
        return 0;
    }
    d->fd = fd;
    d->base = d->size = d->pos = 0;
    return d;
}

int dirfd(void *dir)
{
    struct boot_DIR *d = dir;
    if (!d) return checked(-9); /* EBADF */
    return d->fd;
}

void *readdir(void *dir)
{
    struct boot_DIR *d = dir;
    if (dirfd(d) < 0) return 0;
    if (d->pos == d->size)
    {
        long n = checked(bsd_call(344, d->fd, d->buf, sizeof(d->buf), &d->base));
        if (n <= 0) return 0;
        d->size = n;
        d->pos = 0;
    }

    /* The entry remains valid until the next call on this stream. */
    struct boot_dirent *entry = (struct boot_dirent *)(d->buf + d->pos);
    long header = entry->d_name - (char *)entry;
    long remaining = d->size - d->pos;
    if (remaining <= header || entry->d_reclen > remaining ||
        entry->d_reclen <= header + entry->d_namlen ||
        entry->d_namlen >= sizeof(entry->d_name))
    {
        errno = 5; /* EIO */
        return 0;
    }
    d->pos += entry->d_reclen;
    return entry;
}

int closedir(void *dir)
{
    int fd = dirfd(dir);
    if (fd < 0) return -1;
    int result = close(fd);
    free(dir);
    return result;
}

int execve(const char *path, char *const argv[], char *const envp[])
{
    return checked(bsd_call(59, path, argv, envp));
}
int execv(const char *path, char *const argv[]) { return execve(path, argv, environ); }
int execvp(const char *file, char *const argv[]);

/* Count the arguments on a copy of the TinyCC register/stack cursor.
 * Keep argv on the stack: callers may be between fork and exec. */
static int exec_list(const char *file, const char *arg, __va_list_struct *ap,
                     int search)
{
    __va_list_struct scan = *ap;
    size_t count = 0;
    if (arg)
    {
        count = 1;
        while (next_va_long(&scan))
            count++;
    }
    char *argv[count + 1];
    argv[0] = (char *)arg;
    for (size_t i = 1; i <= count; i++)
        argv[i] = (char *)next_va_long(ap);
    return search ? execvp(file, argv) : execv(file, argv);
}

int execl(const char *path, const char *arg, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return exec_list(path, arg, &ap, 0);
}

int execlp(const char *file, const char *arg, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return exec_list(file, arg, &ap, 1);
}
/* Make passes the recipe environment to execvp. Preserve its PATH, in
 * particular the ordering of the bootstrap and platform tool directories. */
int execvp(const char *file, char *const argv[])
{
    const char *dir, *end;
    size_t len, n;
    int denied = 0;
    char path[1024];
    if (!*file)
    {
        errno = 2;
        return -1;
    }
    if (strchr(file, '/')) return execve(file, argv, environ);
    dir = getenv("PATH");
    if (!dir) dir = "/usr/bin:/bin";
    len = strlen(file);
    for (;;)
    {
        end = strchr(dir, ':');
        n = end ? end - dir : strlen(dir);
        if (n + len + 2 <= sizeof(path))
        {
            memcpy(path, dir, n);
            if (n) path[n++] = '/';
            memcpy(path + n, file, len + 1);
            execve(path, argv, environ);
            if (errno == 13)
                denied = 1;
            else if (errno != 2 && errno != 20)
                return -1;
        }
        if (!end) break;
        dir = end + 1;
    }
    errno = denied ? 13 : 2;
    return -1;
}
int fork(void) { return checked(sys_fork()); }
int pipe(int *fds) { return checked(sys_pipe(fds)); }
int dup(int fd) { return checked(bsd_call(41, fd)); }
int dup2(int oldfd, int newfd) { return checked(bsd_call(90, oldfd, newfd)); }
int wait4(int pid, int *status, int options, void *rusage)
{
    return checked(bsd_call(7, pid, status, options, rusage));
}
int wait(int *status) { return wait4(-1, status, 0, 0); }
int waitpid(int pid, int *status, int options)
{
    return wait4(pid, status, options, 0);
}

/* Awk expects a wait status, including the exit code in the high byte. */
int system(const char *command)
{
    int status, child, result;
    if (!command) return access("/bin/sh", 1) == 0;
    child = fork();
    if (child < 0) return -1;
    if (child == 0)
    {
        char *args[] = {"sh", "-c", (char *)command, 0};
        execv("/bin/sh", args);
        _exit(127);
    }
    do
        result = waitpid(child, &status, 0);
    while (result < 0 && errno == 4); /* EINTR */
    return result < 0 ? -1 : status;
}

/* The third argument selects POSIX semantics in XNU. */
int kill(int pid, int sig) { return checked(bsd_call(37, pid, sig, 1)); }
/* signal.h uses 32-bit sigset_t. A long here overwrites the stack in
 * Make's unblock_all_sigs() after fork. */
int sigemptyset(unsigned int *set)
{
    if (set) *set = 0;
    return 0;
}
int sigfillset(unsigned int *set)
{
    *set = ~0U;
    return 0;
}
static unsigned int signal_bit(int sig)
{
    if (sig > 0 && sig < 32) return 1U << (sig - 1);
    errno = 22; /* EINVAL */
    return 0;
}
int sigaddset(unsigned int *set, int sig)
{
    unsigned int bit = signal_bit(sig);
    if (!bit) return -1;
    *set |= bit;
    return 0;
}
int sigdelset(unsigned int *set, int sig)
{
    unsigned int bit = signal_bit(sig);
    if (!bit) return -1;
    *set &= ~bit;
    return 0;
}
int sigismember(const unsigned int *set, int sig)
{
    unsigned int bit = signal_bit(sig);
    if (!bit) return -1;
    return (*set & bit) != 0;
}
int sigprocmask(int how, const unsigned int *set, unsigned int *oldset)
{
    return stat_result(bsd_call(48, how, set, oldset));
}
int sigpending(unsigned int *set) { return checked(bsd_call(52, set)); }
int sigsuspend(const unsigned int *mask) { return checked(bsd_call(111, *mask)); }
int raise(int sig) { return kill(getpid(), sig); }

/* Darwin supplies the signal number as the third argument to a user
 * trampoline. XNU's bsd/dev/i386/unix_signal.c describes the stack and
 * registers. Return the same context and validation token to sigreturn. */
typedef void (*signal_handler)(int);
static void deliver_signal(signal_handler handler, int style, int sig, void *info,
                           void *context, unsigned long token)
{
    handler(sig);
    /* Like libplatform's x86_64/_sigtramp.s, request UC_FLAVOR even
     * for a one-argument handler delivered with UC_TRAD. */
    bsd_call(184, context, 30, token);
    _exit(128 + sig); /* Successful sigreturn resumes the interrupted code. */
}

struct boot_sigaction
{
    signal_handler handler;
    unsigned int mask;
    int flags;
};
int sigaction(int sig, const struct boot_sigaction *act, struct boot_sigaction *old)
{
    /* Only the kernel's input structure includes the trampoline. */
    struct
    {
        signal_handler handler;
        void (*trampoline)(signal_handler, int, int, void *, void *, unsigned long);
        unsigned int mask;
        int flags;
    } action;
    if (act)
    {
        action.handler = act->handler;
        action.trampoline = deliver_signal;
        action.mask = act->mask;
        action.flags = act->flags | 0x0400; /* SA_VALIDATE_SIGRETURN_FROM_SIGTRAMP */
    }
    return checked(bsd_call(46, sig, act ? &action : 0, old));
}
signal_handler signal(int sig, signal_handler handler)
{
    struct boot_sigaction act = {handler, 0, 2 /* SA_RESTART */}, old;
    if (sigaction(sig, &act, &old) < 0) return (signal_handler)-1;
    return old.handler;
}

void sync(void) {}
/* Darwin syscall 116 takes an optional third output for mach_absolute_time. */
int gettimeofday(void *tv, void *tz) { return stat_result(bsd_call(116, tv, tz, 0)); }
int settimeofday(const void *tv, const void *tz) { return 0; }
struct boot_tm
{
    int tm_sec;
    int tm_min;
    int tm_hour;
    int tm_mday;
    int tm_mon;
    int tm_year;
    int tm_wday;
    int tm_yday;
    int tm_isdst;
};
struct boot_lconv
{
    char *decimal_point;
    char *thousands_sep;
    char *grouping;
    char *int_curr_symbol;
    char *currency_symbol;
    char *mon_decimal_point;
    char *mon_thousands_sep;
    char *mon_grouping;
    char *positive_sign;
    char *negative_sign;
    char int_frac_digits;
    char frac_digits;
    char p_cs_precedes;
    char p_sep_by_space;
    char n_cs_precedes;
    char n_sep_by_space;
    char p_sign_posn;
    char n_sign_posn;
};
static struct boot_lconv c_lconv = {".", "",  "",  "",  "",  "",  "",  "",  "",
                                    "",  127, 127, 127, 127, 127, 127, 127, 127};
long time(long *t)
{
    long tv[2];
    if (gettimeofday(tv, 0) < 0) return -1;
    if (t) *t = tv[0];
    return tv[0];
}
/* The early tools use UTC so parsing a source timestamp needs neither a
 * time-zone database nor the builder's local daylight saving rules. */
static long floor_div(long n, int divisor) { return n / divisor - (n % divisor < 0); }

static long leap_days(long year)
{
    return floor_div(year, 4) - floor_div(year, 100) + floor_div(year, 400);
}

static long jan1(long year)
{
    return (year - 1970) * 365 + leap_days(year - 1) - leap_days(1969);
}

static int month_days(long year, int month)
{
    static int lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    if (month != 1) return lengths[month];
    return 28 + (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0));
}

struct boot_tm *gmtime(const long *seconds)
{
    static struct boot_tm result;
    long day = floor_div(*seconds, 86400);
    long within_day = *seconds % 86400;
    if (within_day < 0) within_day += 86400;

    /* Each Gregorian cycle has 146097 days in 400 years. Estimate the
     * year and correct for the position of leap days within the cycle. */
    long year = 1970 + floor_div(day * 400, 146097);
    while (day < jan1(year))
        year--;
    while (day >= jan1(year + 1))
        year++;
    if (year - 1900 < -2147483647L - 1 || year - 1900 > 2147483647L)
    {
        errno = 84; /* EOVERFLOW */
        return 0;
    }

    result.tm_year = year - 1900;
    result.tm_yday = day - jan1(year);
    result.tm_wday = ((day + 4) % 7 + 7) % 7;
    int month = 0;
    int remaining = result.tm_yday;
    while (remaining >= month_days(year, month))
    {
        remaining -= month_days(year, month);
        month++;
    }
    result.tm_mon = month;
    result.tm_mday = remaining + 1;
    result.tm_hour = within_day / 3600;
    result.tm_min = (within_day / 60) % 60;
    result.tm_sec = within_day % 60;
    result.tm_isdst = 0;
    return &result;
}

struct boot_tm *localtime(const long *seconds) { return gmtime(seconds); }

long mktime(struct boot_tm *tm)
{
    long years = floor_div(tm->tm_mon, 12);
    long year = 1900L + tm->tm_year + years;
    int month = tm->tm_mon - 12 * years;
    long day = jan1(year) + tm->tm_mday - 1;
    for (int i = 0; i < month; i++)
        day += month_days(year, i);

    long seconds = ((day * 24 + tm->tm_hour) * 60 + tm->tm_min) * 60 + tm->tm_sec;
    struct boot_tm *normalized = gmtime(&seconds);
    if (!normalized) return -1;
    *tm = *normalized;
    return seconds;
}

int snprintf(char *, size_t, const char *, ...);

char *asctime(const struct boot_tm *tm)
{
    static char *weekdays[] = {"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"};
    static char *months[] = {"Jan", "Feb", "Mar", "Apr", "May", "Jun",
                             "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
    static char text[40];
    if (!tm || tm->tm_wday < 0 || tm->tm_wday > 6 || tm->tm_mon < 0 || tm->tm_mon > 11)
        return 0;
    snprintf(text, sizeof(text), "%s %s %2d %02d:%02d:%02d %ld\n",
             weekdays[tm->tm_wday], months[tm->tm_mon], tm->tm_mday, tm->tm_hour,
             tm->tm_min, tm->tm_sec, 1900L + tm->tm_year);
    return text;
}

char *ctime(const long *seconds) { return asctime(localtime(seconds)); }
size_t strftime(char *s, size_t max, const char *fmt, const void *tm)
{
    if (max) s[0] = 0;
    return 0;
}
long clock(void) { return 0; }
char *setlocale(int category, const char *locale) { return "C"; }
struct boot_lconv *localeconv(void) { return &c_lconv; }
int atexit(void (*fn)(void))
{
    struct exit_handler *handler = malloc(sizeof(*handler));
    if (!handler) return -1;
    handler->run = fn;
    handler->next = exit_handlers;
    exit_handlers = handler;
    return 0;
}
int putenv(char *s)
{
    char *eq = strchr(s, '=');
    char **next;
    size_t i, key;
    if (!eq || eq == s)
    {
        errno = 22;
        return -1;
    }
    key = eq - s + 1;
    for (i = 0; environ && environ[i]; ++i)
    {
        if (!strncmp(environ[i], s, key))
        {
            environ[i] = s;
            return 0;
        }
    }
    next = malloc((i + 2) * sizeof(char *));
    if (!next)
    {
        errno = 12;
        return -1;
    }
    if (i) memcpy(next, environ, i * sizeof(char *));
    next[i] = s;
    next[i + 1] = 0;
    environ = next;
    return 0;
}

/* The compiler reading this file may still ignore floating constants.
 * Construct binary32 and binary64 values with integers only. TinyCC
 * handles hex literals itself and calls ldexp for their binary exponent.
 *
 * Round the exact decimal ratio to nearest, ties to even. All binary64
 * rounding boundaries have terminating decimals with fewer than 800
 * significant digits. Beyond that a sticky bit is enough. The largest
 * denominator needed is 10^1123, well below 128 32-bit words.
 */
struct magnitude
{
    unsigned int limb[128];
    int used;
};

static void scale_add(struct magnitude *x, unsigned int scale, unsigned long carry)
{
    int i;
    for (i = 0; i < x->used; ++i)
    {
        carry += (unsigned long)x->limb[i] * scale;
        x->limb[i] = carry;
        carry >>= 32;
    }
    if (carry) x->limb[x->used++] = carry;
}
static int magnitude_cmp(const struct magnitude *a, const struct magnitude *b)
{
    int i;
    if (a->used != b->used) return a->used - b->used;
    for (i = a->used - 1; i >= 0; --i)
        if (a->limb[i] != b->limb[i]) return a->limb[i] > b->limb[i] ? 1 : -1;
    return 0;
}
static void magnitude_sub(struct magnitude *a, const struct magnitude *b)
{
    unsigned long borrow = 0;
    int i;
    for (i = 0; i < a->used; ++i)
    {
        unsigned long diff = (unsigned long)a->limb[i] - borrow;
        if (i < b->used) diff -= b->limb[i];
        a->limb[i] = diff;
        borrow = diff >> 63;
    }
    while (a->used && !a->limb[a->used - 1])
        --a->used;
}

static unsigned long decimal_bits(const char *s, char **end, int precision, int bias)
{
    struct magnitude n, d;
    int point = 0, any = 0, digits = 0, sticky = 0, exponent = 0;
    int keep, cmp, sign, min = 1 - bias;
    long scale = 0;
    unsigned long significand = 0, sign_bit;
    if (end) *end = (char *)s;
    while (*s == ' ' || (*s >= '\t' && *s <= '\r'))
        ++s;
    sign = *s == '-';
    sign_bit = (unsigned long)sign << (precision == 53 ? 63 : 31);
    if (*s == '-' || *s == '+') ++s;
    n.used = 0;
    d.used = 1;
    d.limb[0] = 1;
    for (;;)
    {
        if (*s == '.' && !point)
        {
            point = 1;
        }
        else if (*s >= '0' && *s <= '9')
        {
            any = 1;
            scale -= point;
            if (digits < 800)
            {
                scale_add(&n, 10, *s - '0');
                if (n.used) ++digits;
            }
            else
            {
                ++scale;
                if (*s != '0') sticky = 1;
            }
        }
        else
            break;
        ++s;
    }
    if (!any) return 0;
    if (*s == 'e' || *s == 'E')
    {
        const char *p = s + 1;
        int neg = *p == '-';
        long power = 0;
        if (*p == '+' || *p == '-') ++p;
        if (*p >= '0' && *p <= '9')
        {
            do
            {
                if (power < 1000000000) power = power * 10 + (*p - '0');
                ++p;
            } while (*p >= '0' && *p <= '9');
            scale += neg ? -power : power;
            s = p;
        }
    }
    if (end) *end = (char *)s;
    if (!digits) return sign_bit;
    if (scale + digits > 309) goto overflow;
    if (scale + digits < -323) goto underflow;
    while (scale > 0)
    {
        scale_add(&n, 10, 0);
        --scale;
    }
    while (scale < 0)
    {
        scale_add(&d, 10, 0);
        ++scale;
    }
    while (magnitude_cmp(&n, &d) >= 0)
    {
        scale_add(&d, 2, 0);
        ++exponent;
    }
    while (magnitude_cmp(&n, &d) < 0)
    {
        scale_add(&n, 2, 0);
        --exponent;
    }
    if (exponent > bias) goto overflow;
    keep = precision;
    if (exponent < min)
    {
        keep -= min - exponent;
        if (keep < 0) goto underflow;
        exponent = min;
    }
    while (keep-- > 0)
    {
        significand <<= 1;
        if (magnitude_cmp(&n, &d) >= 0)
        {
            ++significand;
            magnitude_sub(&n, &d);
        }
        scale_add(&n, 2, 0);
    }
    cmp = magnitude_cmp(&n, &d);
    if (cmp > 0 || (cmp == 0 && (sticky || (significand & 1)))) ++significand;
    if (!significand) goto underflow;
    if (exponent == bias && significand == (1UL << precision)) goto overflow;
    return sign_bit |
           (((unsigned long)(exponent - min) << (precision - 1)) + significand);
overflow:
    errno = 34;
    return sign_bit | ((unsigned long)(2 * bias + 1) << (precision - 1));
underflow:
    errno = 34;
    return sign_bit;
}
float strtof(const char *s, char **end)
{
    union
    {
        unsigned int bits;
        float value;
    } f;
    f.bits = decimal_bits(s, end, 24, 127);
    return f.value;
}
double strtod(const char *s, char **end)
{
    union
    {
        unsigned long bits;
        double value;
    } d;
    d.bits = decimal_bits(s, end, 53, 1023);
    return d.value;
}
/* The bootstrap only requires double precision for decimal literals. */
long double strtold(const char *s, char **end) { return strtod(s, end); }
double atof(const char *s) { return strtod(s, 0); }
double ldexp(double x, int e)
{
    if (e > 2100) e = 2100;
    if (e < -2100) e = -2100;
    while (e > 0)
    {
        x *= 2;
        --e;
    }
    while (e < 0)
    {
        x /= 2;
        ++e;
    }
    return x;
}
double frexp(double x, int *e)
{
    union
    {
        unsigned long bits;
        double value;
    } d;
    int exp;
    d.value = x;
    exp = (d.bits >> 52) & 2047;
    *e = 0;
    if (exp == 2047 || !(d.bits << 1)) return x;
    if (!exp)
    {
        d.value = x * (1UL << 54);
        exp = ((d.bits >> 52) & 2047) - 54;
    }
    *e = exp - 1022;
    d.bits = (d.bits & 0x800fffffffffffffUL) | (1022UL << 52);
    return d.value;
}
double fabs(double x) { return x < 0 ? -x : x; }
double log(double x)
{
    double y, y2, term, sum;
    int k = 0, n;
    if (x <= 0) return 0;
    while (x > 1.5)
    {
        x *= 0.5;
        k++;
    }
    while (x < 0.75)
    {
        x *= 2.0;
        k--;
    }
    y = (x - 1.0) / (x + 1.0);
    y2 = y * y;
    term = y;
    sum = 0.0;
    for (n = 1; n < 60; n += 2)
    {
        sum += term / (double)n;
        term *= y2;
    }
    return 2.0 * sum + (double)k * 0.69314718055994530942;
}
double exp(double x)
{
    double term = 1.0, sum = 1.0, factor = 1.0;
    int halve_count = 0, iter;
    if (x < 0) return 1.0 / exp(-x);
    while (x > 1.0)
    {
        x *= 0.5;
        halve_count++;
    }
    for (iter = 1; iter < 40; iter++)
    {
        term *= x / (double)iter;
        sum += term;
    }
    while (halve_count--)
    {
        factor = sum;
        sum = factor * factor;
    }
    return sum;
}
/* NOTE: a 64-bit unsigned<->float cast (e.g. (double)x where x is unsigned
   long) is lowered by tcc into a call to the very runtime helper being
   defined here, which would make these functions recurse into themselves
   forever.  tcc emits *inline* hardware conversions only for the *signed*
   64-bit and the 32-bit casts, so we implement the unsigned 64-bit helpers
   in terms of signed 64-bit casts plus the standard shift/sticky-bit trick.
   The signed helpers (__floatdidf/__fixdfdi) compile to inline cvtsi2sd /
   cvttsd2si and are safe as plain casts. */
double __floatundidf(unsigned long x)
{
    if ((long)x >= 0) return (double)(long)x;
    return (double)(long)((x >> 1) | (x & 1)) * 2.0;
}
double __floatdidf(long x) { return (double)x; }
long double __floatundixf(unsigned long x)
{
    if ((long)x >= 0) return (long double)(long)x;
    return (long double)(long)((x >> 1) | (x & 1)) * 2.0L;
}
unsigned long __fixunsdfdi(double x)
{
    if (x < 0) return 0;
    if (x < 9223372036854775808.0) return (unsigned long)(long)x;
    return (unsigned long)(long)(x - 9223372036854775808.0) + 0x8000000000000000UL;
}
long __fixdfdi(double x) { return (long)x; }
unsigned long __fixunsxfdi(long double x)
{
    if (x < 0) return 0;
    if (x < 9223372036854775808.0L) return (unsigned long)(long)x;
    return (unsigned long)(long)(x - 9223372036854775808.0L) + 0x8000000000000000UL;
}
int sscanf(const char *s, const char *fmt, long a, long b, long c_arg, long d)
{
    long args[4];
    int assigned = 0, argi = 0;
    args[0] = a;
    args[1] = b;
    args[2] = c_arg;
    args[3] = d;
    while (*fmt)
    {
        if (isspace(*fmt))
        {
            while (isspace(*fmt))
                fmt++;
            while (isspace(*s))
                s++;
            continue;
        }
        if (*fmt != '%')
        {
            if (*s != *fmt) return assigned;
            s++;
            fmt++;
            continue;
        }
        fmt++;
        if (*fmt == '%')
        {
            if (*s != '%') return assigned;
            s++;
            fmt++;
            continue;
        }
        int longflag = 0;
        while (*fmt == 'h' || *fmt == 'l' || *fmt == 'L' || *fmt == 'z' ||
               *fmt == 't' || *fmt == 'j')
        {
            if (*fmt == 'l' || *fmt == 'L' || *fmt == 'z' || *fmt == 't' || *fmt == 'j')
                longflag = 1;
            fmt++;
        }
        if (argi >= 4) return assigned;
        if (*fmt == 'd' || *fmt == 'i' || *fmt == 'u' || *fmt == 'x')
        {
            char *end;
            int base = *fmt == 'x' ? 16 : 10;
            long value;
            while (isspace(*s))
                s++;
            if (base == 16 && s[0] == '0' && (s[1] == 'x' || s[1] == 'X')) s += 2;
            value = strtol(s, &end, base);
            if (end == s) return assigned;
            if (longflag)
                *(long *)args[argi++] = value;
            else
                *(int *)args[argi++] = (int)value;
            assigned++;
            s = end;
        }
        else if (*fmt == 's')
        {
            char *out = (char *)args[argi++];
            while (isspace(*s))
                s++;
            if (!*s) return assigned;
            while (*s && !isspace(*s))
                *out++ = *s++;
            *out = 0;
            assigned++;
        }
        else if (*fmt == 'c')
        {
            *(char *)args[argi++] = *s++;
            assigned++;
        }
        else
            return assigned;
        if (*fmt) fmt++;
    }
    return assigned;
}
int sprintf(char *b, const char *f, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return format_buffer_va(b, (size_t)-1, f, &ap);
}
int snprintf(char *b, size_t n, const char *f, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return format_buffer_va(b, n, f, &ap);
}
int vsprintf(char *b, const char *f, void *ap)
{
    return format_buffer_va(b, (size_t)-1, f, (__va_list_struct *)ap);
}
int vsnprintf(char *b, size_t n, const char *f, void *ap)
{
    return format_buffer_va(b, n, f, (__va_list_struct *)ap);
}
int vasprintf(char **out, const char *f, void *ap)
{
    __va_list_struct copy = *(__va_list_struct *)ap;
    int n = vsnprintf(0, 0, f, &copy);
    *out = n < 0 ? 0 : malloc((size_t)n + 1);
    return *out ? vsnprintf(*out, (size_t)n + 1, f, ap) : -1;
}
int asprintf(char **out, const char *fmt, ...)
{
    __va_list_struct ap;
    __va_start(&ap, __builtin_frame_address(0));
    return vasprintf(out, fmt, &ap);
}
void unlock_std_streams(void) {}

/* libgcc unwinder stubs.  This toolchain does not implement DWARF exception
 * unwinding (the as-filter drops .eh_frame/.gcc_except_tab), so C++ exceptions
 * cannot propagate.  These symbols are referenced by libstdc++'s cleanup paths
 * but are only reached when an exception is actually thrown; provide stubs so
 * non-throwing C++ programs link.  If reached, abort loudly. */
void _Unwind_Resume(void *exc)
{
    fputs("_Unwind_Resume: C++ exceptions unsupported\n", stderr);
    _exit(134);
}
long _Unwind_Resume_or_Rethrow(void *exc)
{
    fputs("_Unwind_Resume_or_Rethrow: C++ exceptions unsupported\n", stderr);
    _exit(134);
    return 0;
}
long _Unwind_RaiseException(void *exc)
{
    fputs("_Unwind_RaiseException: C++ exceptions unsupported\n", stderr);
    _exit(134);
    return 0;
}
void _Unwind_DeleteException(void *exc) {}
long _Unwind_GetLanguageSpecificData(void *ctx) { return 0; }
long _Unwind_GetRegionStart(void *ctx) { return 0; }
long _Unwind_GetIPInfo(void *ctx, int *ip_before)
{
    if (ip_before) *ip_before = 0;
    return 0;
}
long _Unwind_GetIP(void *ctx) { return 0; }
void _Unwind_SetIP(void *ctx, long v) {}
long _Unwind_GetGR(void *ctx, int i) { return 0; }
void _Unwind_SetGR(void *ctx, int i, long v) {}
long _Unwind_GetTextRelBase(void *ctx) { return 0; }
long _Unwind_GetDataRelBase(void *ctx) { return 0; }
long _Unwind_GetCFA(void *ctx) { return 0; }

/* fnmatch(3): shell glob matching.  gcc-10's genattrtab uses fnmatch(pat, name,
 * 0) for define_bypass patterns.  libiberty ships a fallback fnmatch.c but it
 * compiles to nothing once configure sees our <fnmatch.h> (HAVE_FNMATCH), so we
 * must provide the symbol here.  Returns 0 on match, 1 (FNM_NOMATCH) otherwise.
 * Supports * ? [..] ranges/negation and backslash escapes; honours FNM_NOESCAPE
 * (0x01) and FNM_PATHNAME (0x02). */
int fnmatch(const char *p, const char *s, int flags)
{
    for (;;)
    {
        char pc = *p;
        p = p + 1;
        if (pc == 0)
        {
            return (*s == 0) ? 0 : 1;
        }
        else if (pc == '?')
        {
            if (*s == 0) return 1;
            if ((flags & 0x02) && *s == '/') return 1;
            s = s + 1;
        }
        else if (pc == '*')
        {
            while (*p == '*')
                p = p + 1;
            if (*p == 0)
            {
                if (flags & 0x02)
                {
                    const char *t = s;
                    while (*t)
                    {
                        if (*t == '/') return 1;
                        t = t + 1;
                    }
                }
                return 0;
            }
            while (*s)
            {
                if (fnmatch(p, s, flags) == 0) return 0;
                if ((flags & 0x02) && *s == '/') break;
                s = s + 1;
            }
            return fnmatch(p, s, flags);
        }
        else if (pc == '[')
        {
            int neg = 0;
            int matched = 0;
            int first = 1;
            char sc = *s;
            if (sc == 0) return 1;
            if ((flags & 0x02) && sc == '/') return 1;
            if (*p == '!' || *p == '^')
            {
                neg = 1;
                p = p + 1;
            }
            while (*p && (*p != ']' || first))
            {
                char lo = *p;
                if (lo == '\\' && !(flags & 0x01) && p[1])
                {
                    lo = p[1];
                    p = p + 2;
                }
                else
                    p = p + 1;
                if (*p == '-' && p[1] != ']' && p[1] != 0)
                {
                    char hi = p[1];
                    if (hi == '\\' && !(flags & 0x01) && p[2])
                    {
                        hi = p[2];
                        p = p + 3;
                    }
                    else
                        p = p + 2;
                    if ((unsigned char)sc >= (unsigned char)lo &&
                        (unsigned char)sc <= (unsigned char)hi)
                        matched = 1;
                }
                else
                {
                    if (sc == lo) matched = 1;
                }
                first = 0;
            }
            if (*p == ']') p = p + 1;
            if (matched == neg) return 1;
            s = s + 1;
        }
        else if (pc == '\\' && !(flags & 0x01))
        {
            char lit = *p;
            p = p + 1;
            if (lit == 0) return 1;
            if (*s != lit) return 1;
            s = s + 1;
        }
        else
        {
            if (*s != pc) return 1;
            s = s + 1;
        }
    }
}

/* libgcc helper: gcc-10's cc1 emits a call to __popcountdi2 for
   __builtin_popcountll when the target has no popcnt insn (we build with
   -mno-sse3 and no -mpopcnt).  Simple bit loop — correctness over speed,
   and it avoids the 64-bit multiply/magic-constant trick. */
int __popcountdi2(long long a)
{
    unsigned long long x = (unsigned long long)a;
    int count = 0;
    while (x)
    {
        count = count + (int)(x & 1);
        x = x >> 1;
    }
    return count;
}
