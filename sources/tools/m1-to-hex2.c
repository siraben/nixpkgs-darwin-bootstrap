/* Translate the M1 subset emitted by elf64-to-m1 into hex2.
 *
 * A relocation can name a byte inside another object. For example,
 * &table_plus_8 needs a label eight bytes after :table. First measure
 * the image and collect names. Then emit bytes, adding only the missing
 * labels, and let hex2 resolve the references as usual.
 *
 *   m1-to-hex2 combined.M1 > combined.hex2 2> layout
 */
#include "boot-stream.h"
#include "macho-layout.h"

struct label
{
    struct label *next;
    unsigned long address; /* zero until defined */
    int explicit_label;
    char name[];
};

#define BUCKETS 262144
static struct label **names;
static struct label **aliases;
static size_t alias_count, next_alias;
static unsigned long data_address;

static struct label *lookup(const char *name, int create)
{
    unsigned hash = 5381;
    for (const unsigned char *s = (const unsigned char *)name; *s; s++)
        hash = hash * 33 + *s;
    struct label **bucket = &names[hash % BUCKETS];
    for (struct label *p = *bucket; p; p = p->next)
        if (!strcmp(p->name, name)) return p;
    if (!create) return NULL;

    struct label *p = checked_alloc(sizeof(*p) + strlen(name) + 1);
    strcpy(p->name, name);
    p->address = 0;
    p->explicit_label = 0;
    p->next = *bucket;
    *bucket = p;
    return p;
}

/* The symbol itself can contain "_plus_". Only a final hexadecimal
 * suffix denotes an offset. Ordinary unresolved names belong to hex2. */
static unsigned long resolve(const char *name)
{
    const char *suffix = NULL, *p = name;
    while ((p = strstr(p, "_plus_")) != NULL)
    {
        suffix = p;
        p += 6;
    }
    if (!suffix || !suffix[6]) return 0;
    const char *digits = suffix + 6;
    if (strspn(digits, "0123456789abcdefABCDEF") != strlen(digits)) return 0;

    char base[4096];
    memcpy(base, name, suffix - name);
    base[suffix - name] = 0;
    struct label *label = lookup(base, 0);
    if (!label || !label->explicit_label) return 0;
    while (*digits == '0')
        digits++;
    if (strlen(digits) > 8) stream_fail("M1 offset out of range");
    unsigned long offset = strtoul(digits, NULL, 16);
    if (offset > 0xffffffffUL - label->address) stream_fail("M1 offset out of range");
    return label->address + offset;
}

static int by_address(const void *left, const void *right)
{
    const struct label *a = *(struct label *const *)left;
    const struct label *b = *(struct label *const *)right;
    if (a->address == b->address) return strcmp(a->name, b->name);
    return a->address < b->address ? -1 : 1;
}

static void plan_aliases(void)
{
    size_t count = 0;
    for (size_t i = 0; i < BUCKETS; i++)
        for (struct label *p = names[i]; p; p = p->next)
            if (!p->address) count++;
    if (!count) return;

    aliases = checked_alloc(count * sizeof(*aliases));
    for (size_t i = 0; i < BUCKETS; i++)
        for (struct label *p = names[i]; p; p = p->next)
            if (!p->address && (p->address = resolve(p->name)) != 0)
                aliases[alias_count++] = p;
    qsort(aliases, alias_count, sizeof(*aliases), by_address);
}

static void emit_aliases(unsigned long address)
{
    while (next_alias < alias_count && aliases[next_alias]->address == address)
    {
        stream_put(':');
        stream_string(aliases[next_alias++]->name);
        stream_put('\n');
    }
}

/* Skip comments while the original line boundaries are still available. */
static int token(FILE *file, char *word, size_t size)
{
    int c;
    for (;;)
    {
        c = stream_get(file);
        if (c == EOF) return 0;
        if (c == '#' || c == ';')
        {
            do
            {
                c = stream_get(file);
            } while (c != EOF && c != '\n');
        }
        else if (c != ' ' && c != '\t' && c != '\r' && c != '\n')
            break;
    }
    size_t length = 0;
    do
    {
        if (length + 1 >= size) stream_fail("M1 token too long");
        word[length++] = c;
        c = stream_get(file);
    } while (c != EOF && c != ' ' && c != '\t' && c != '\r' && c != '\n');
    word[length] = 0;
    return length;
}

static int hex_digit(int c)
{
    if (c >= '0' && c <= '9') return c;
    if (c >= 'A' && c <= 'F') return c;
    if (c >= 'a' && c <= 'f') return c - 'a' + 'A';
    stream_fail("invalid hex byte in M1 input");
    return 0;
}

static unsigned long translate(FILE *file, int emit)
{
    unsigned long address = BASE + HEADER;
    data_address = 0;
    char word[4096];
    int length;
    while ((length = token(file, word, sizeof(word))))
    {
        if (word[0] == ':' && !strcmp(word, ":ELF_data"))
        {
            if (data_address) stream_fail("duplicate :ELF_data");
            if (emit) emit_aliases(address);
            unsigned long boundary = (address + ALIGN - 1) & ~(ALIGN - 1);
            data_address = boundary;
            if (emit)
            {
                while (address < boundary)
                {
                    stream_string("00\n");
                    address++;
                }
            }
            address = boundary;
        }
        if (emit) emit_aliases(address);

        if (word[0] == ':')
        {
            if (!emit)
            {
                struct label *label = lookup(word + 1, 1);
                label->address = address;
                label->explicit_label = 1;
            }
        }
        else if (word[0] == '%' || word[0] == '&')
        {
            if (!emit)
            {
                char *end = strchr(word, '>');
                if (end) *end = 0;
                if (strstr(word, "_plus_")) lookup(word + 1, 1);
            }
            address += 4;
        }
        else
        {
            const char *byte = word;
            if (length == 5 && !strncmp(word, "!0x", 3))
                byte += 3;
            else if (length != 2)
                stream_fail("unsupported M1 token");
            if (emit)
            {
                stream_put(hex_digit(byte[0]));
                stream_put(hex_digit(byte[1]));
                stream_put('\n');
            }
            address++;
            continue;
        }
        if (emit)
        {
            stream_string(word);
            stream_put('\n');
        }
    }
    if (emit) emit_aliases(address);
    return address;
}

int main(int argc, char **argv)
{
    if (argc != 2) stream_fail("usage: m1-to-hex2 combined.M1");
    FILE *file = fopen(argv[1], "rb");
    if (!file) stream_fail("cannot open M1 input");
    names = calloc(BUCKETS, sizeof(*names));
    if (!names) stream_fail("out of memory");
    unsigned long end = translate(file, 0);
    if (!data_address) stream_fail("missing :ELF_data");
    if (end > 0xffffffffUL) stream_fail("M1 image exceeds 32-bit address space");
    plan_aliases();

    if (fseek(file, 0, SEEK_SET)) stream_fail("cannot rewind M1 input");
    stream_reset();
    if (translate(file, 1) != end) stream_fail("M1 input changed during translation");
    if (next_alias != alias_count) stream_fail("M1 offset outside a byte boundary");
    stream_flush();
    fclose(file);
    fprintf(stderr, "DATA_VMADDR=%lX DATA_END=%lX\n", data_address, end);
    return 0;
}
