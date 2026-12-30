/* Objects and archives made by the Intel assembler and boot-ar.
 * Keep file offsets relative to the start of the member, even when the
 * archive stores an extended name just before the Mach-O header. */
#include "ld.h"

Object *objects;
static Object **tail = &objects;

void fail(const char *detail, const char *path)
{
    fprintf(stderr, "%s: %s", program_name, detail);
    if (path) fprintf(stderr, ": %s", path);
    fputc('\n', stderr);
    exit(1);
}

void *allocate(size_t count, size_t size)
{
    if (size && count > LIMIT / size) fail("table too large", NULL);
    void *p = calloc(count ? count : 1, size);
    if (!p) fail("out of memory", NULL);
    return p;
}

char *join(const char *a, const char *b, const char *c)
{
    char *s = allocate(strlen(a) + strlen(b) + strlen(c) + 1, 1);
    strcpy(s, a);
    strcat(s, b);
    return strcat(s, c);
}

char *read_file(const char *path, unsigned *length)
{
    FILE *f = fopen(path, "rb");
    if (!f || fseek(f, 0, SEEK_END)) fail("cannot open", path);
    long n = ftell(f);
    if (n < 0 || n > LIMIT) fail("bad file size", path);
    char *p = allocate(n + 1, 1);
    rewind(f);
    if (fread(p, 1, n, f) != (size_t)n || fclose(f)) fail("cannot read", path);
    *length = n;
    return p;
}

static const void *table(const char *path, const char *data, unsigned size,
                         unsigned start, uint64_t count, unsigned width)
{
    if (start > size || count > (size - start) / width) fail("truncated object", path);
    return data + start;
}

static Object *add_object(const char *path, int selected)
{
    Object *obj = allocate(1, sizeof(Object));
    obj->path = path;
    obj->selected = selected;
    *tail = obj;
    tail = &obj->next;
    return obj;
}

/* -sectcreate gives Clang its embedded Info.plist. A raw file acts
 * like an object containing one section, no symbols and no fixups. */
void add_section(const char *segment, const char *name, const char *path)
{
    struct section *h = allocate(1, sizeof(*h));
    if (!*segment || strlen(segment) > sizeof(h->segment))
        fail("bad segment name", segment);
    if (!*name || strlen(name) > sizeof(h->name)) fail("bad section name", name);
    strncpy(h->segment, segment, sizeof(h->segment));
    strncpy(h->name, name, sizeof(h->name));

    Object *obj = add_object(path, 1);
    obj->nsections = 1;
    obj->sections = allocate(1, sizeof(Input));
    obj->sections->header = h;
    unsigned size;
    obj->sections->bytes = read_file(path, &size);
    h->size = size;
}

static void object(const char *path, const char *data, unsigned size, int selected)
{
    const struct header *h = table(path, data, size, 0, 1, sizeof(*h));
    if (h->magic != MH_MAGIC_64 || h->cpu != CPU_X86_64 ||
        (h->type != MH_OBJECT && !(selected && h->type == MH_DYLIB)))
        fail("expected x86_64 Mach-O input", path);

    Object *obj = add_object(path, selected && h->type == MH_OBJECT);
    const char *p = table(path, data, size, sizeof(*h), h->size, 1);
    const char *end = p + h->size;
    for (unsigned i = 0; i < h->count; i++)
    {
        const struct command *cmd = (const void *)p;
        if ((size_t)(end - p) < sizeof(*cmd) || cmd->size < sizeof(*cmd) ||
            cmd->size > end - p)
            fail("bad load command size", path);
        if (cmd->kind == LC_SEGMENT_64)
        {
            const struct segment *seg = (const void *)p;
            if (cmd->size < sizeof(*seg) || seg->count > 255 - obj->nsections ||
                (cmd->size - sizeof(*seg)) / sizeof(struct section) < seg->count)
                fail("bad section table", path);
            unsigned first = obj->nsections;
            obj->nsections += seg->count;
            if (seg->count)
            {
                obj->sections = realloc(obj->sections, obj->nsections * sizeof(Input));
                if (!obj->sections) fail("out of memory", path);
                memset(obj->sections + first, 0, seg->count * sizeof(Input));
            }
            const struct section *s = (const void *)(seg + 1);
            for (unsigned j = 0; j < seg->count; j++, s++)
            {
                Input *in = &obj->sections[first + j];
                in->header = s;
                if (s->align > 28 || s->size > LIMIT) fail("invalid section", path);
                if ((s->flags & 255) != S_ZEROFILL)
                    in->bytes = table(path, data, size, s->offset, s->size, 1);
                in->relocs = table(path, data, size, s->relocations, s->count,
                                   sizeof(struct relocation));
            }
        }
        else if (cmd->kind == LC_ID_DYLIB)
        {
            const struct dylib_command *lib = (const void *)p;
            if (h->type != MH_DYLIB || obj->library || cmd->size < sizeof(*lib) ||
                lib->name < sizeof(*lib) || lib->name >= cmd->size ||
                p[cmd->size - 1] != 0)
                fail("bad library install name", path);
            obj->library = lib;
            obj->install_name = p + lib->name;
        }
        else if (cmd->kind == LC_SYMTAB)
        {
            const struct symtab *tab = (const void *)p;
            if (obj->names || cmd->size < sizeof(*tab)) fail("bad symbol table", path);
            obj->strings = table(path, data, size, tab->strings, tab->size, 1);
            obj->names =
                table(path, data, size, tab->symbols, tab->count, sizeof(struct nlist));
            obj->count = tab->count;
            if (tab->size && obj->strings[tab->size - 1])
                fail("unterminated string table", path);
            for (unsigned j = 0; j < obj->count; j++)
                if (obj->names[j].name >= tab->size) fail("bad symbol name", path);
        }
        p += cmd->size;
    }
    if (p != end) fail("incorrect load command count", path);
    if (h->type == MH_DYLIB && !obj->library) fail("missing library ID", path);
}

static unsigned decimal(const char *p, int width, const char *path)
{
    unsigned n = 0;
    if (*p < '0' || *p > '9') fail("bad archive field", path);
    while (width-- && *p != ' ')
    {
        if (*p < '0' || *p > '9' || n > (LIMIT - 10) / 10)
            fail("bad archive field", path);
        n = n * 10 + *p++ - '0';
    }
    return n;
}

void add_file(const char *path)
{
    unsigned size;
    char *data = read_file(path, &size);
    if (size < 8 || memcmp(data, "!<arch>\n", 8))
    {
        object(path, data, size, 1);
        return;
    }

    for (unsigned pos = 8; pos < size;)
    {
        char *header = data + pos;
        if (size - pos < 60 || header[58] != 96 || header[59] != '\n')
            fail("bad archive header", path);
        unsigned len = decimal(header + 48, 10, path);
        pos += 60;
        if (len > size - pos) fail("truncated archive member", path);
        const char *member = data + pos;
        pos += len + (len & 1);
        char *name;
        if (!memcmp(header, "#1/", 3))
        {
            unsigned n = decimal(header + 3, 13, path);
            if (n > len) fail("bad archive name", path);
            name = allocate(n + 1, 1);
            memcpy(name, member, n);
            member += n;
            len -= n;
        }
        else
        {
            name = allocate(17, 1);
            unsigned n = 0;
            while (n < 16 && header[n] != ' ' && header[n] != '/')
                n++;
            memcpy(name, header, n);
        }
        if (strncmp(name, "__.SYMDEF", 9) && *name)
        {
            char *label = join(path, "(", name);
            object(join(label, ")", ""), member, len, 0);
            free(label);
        }
        free(name);
    }
}
