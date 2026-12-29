/* Select static archive members in link order. Read a manifest with one
 * "O\tpath" (unconditional object) or "M\tpath" (candidate member) per
 * line. Each path names a D/U symbol table from elf64-to-m1 --symbols.
 * Emit zero-based member indices in the order they enter the link.
 *
 * A member may satisfy a reference from a later member, so scan again
 * whenever a pass adds an object. Definitions always win over references,
 * including a definition in the same translation unit. */
#include "boot-stream.h"

#define BUCKETS 65536
typedef struct Symbol Symbol;
typedef struct Entry Entry;
typedef struct Member Member;

struct Symbol
{
    char *name;
    int defined, needed;
    Symbol *next;
};

struct Entry
{
    Symbol *symbol;
    int definition;
    Entry *next;
};

struct Member
{
    Entry *entries;
    int index, selected;
    Member *next;
};

static Symbol **buckets;

static Symbol *intern(const char *name)
{
    const unsigned char *p = (const unsigned char *)name;
    unsigned h = 5381;
    Symbol *s;
    while (*p)
        h = h * 33 + *p++;
    h %= BUCKETS;
    for (s = buckets[h]; s; s = s->next)
        if (strcmp(s->name, name) == 0) return s;
    s = checked_alloc(sizeof(*s));
    s->name = strdup(name);
    if (!s->name) stream_fail("symbol allocation failed");
    s->next = buckets[h];
    s->needed = s->defined = 0;
    buckets[h] = s;
    return s;
}

static Entry *read_table(const char *path)
{
    char line[65536];
    FILE *f = fopen(path, "rb");
    Entry *first = NULL;
    if (!f) stream_fail("cannot open symbol table");
    stream_reset();
    for (;;)
    {
        int c, n = 0;
        Entry *e;
        while ((c = stream_get(f)) != EOF && c != '\n')
        {
            if (n + 1 >= sizeof(line) || c == 0) stream_fail("invalid symbol");
            line[n++] = c;
        }
        if (!n && c == EOF) break;
        line[n] = 0;
        if (n < 3 || line[1] != '\t' || (line[0] != 'D' && line[0] != 'U'))
            stream_fail("invalid symbol table");
        e = checked_alloc(sizeof(*e));
        e->symbol = intern(line + 2);
        e->definition = line[0] == 'D';
        e->next = first;
        first = e;
    }
    fclose(f);
    return first;
}

static void add(Entry *e)
{
    for (; e; e = e->next)
    {
        if (e->definition)
            e->symbol->defined = 1;
        else
            e->symbol->needed = 1;
    }
}

static int wanted(Entry *e)
{
    for (; e; e = e->next)
        if (e->definition && e->symbol->needed && !e->symbol->defined) return 1;
    return 0;
}

int main(void)
{
    int count = 0, changed;
    Member *first = NULL, *last = NULL, *m;
    char line[8192];
    buckets = calloc(BUCKETS, sizeof(*buckets));
    if (!buckets) stream_fail("symbol table allocation failed");
    while (fgets(line, sizeof(line), stdin))
    {
        size_t len = strlen(line);
        if (len < 4 || line[len - 1] != '\n' || line[1] != '\t')
            stream_fail("invalid archive manifest");
        line[len - 1] = 0;
        if (line[0] == 'O')
        {
            add(read_table(line + 2));
        }
        else if (line[0] == 'M')
        {
            m = checked_alloc(sizeof(*m));
            m->entries = read_table(line + 2);
            m->index = count++;
            m->selected = 0;
            m->next = NULL;
            if (last)
                last->next = m;
            else
                first = m;
            last = m;
        }
        else
            stream_fail("unknown archive manifest record");
    }
    do
    {
        changed = 0;
        for (m = first; m; m = m->next)
        {
            if (m->selected || !wanted(m->entries)) continue;
            m->selected = 1;
            add(m->entries);
            printf("%d\n", m->index);
            changed = 1;
        }
    } while (changed);
    return 0;
}
