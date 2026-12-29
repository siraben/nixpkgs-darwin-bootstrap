/* Select static archive members in link order. Read D (definition)
 * and U (undefined) symbols from elf64-to-m1. The runtime and ordinary
 * objects come first. Each M starts a candidate archive member.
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

static char line[65536];

static int read_line(void)
{
    size_t n = 0;
    int c;
    while ((c = stream_get(stdin)) != EOF)
    {
        if (c == '\n')
        {
            line[n] = 0;
            return 1;
        }
        if (!c || n + 1 >= sizeof(line)) stream_fail("invalid symbol");
        line[n++] = c;
    }
    if (n) stream_fail("truncated symbol table");
    return 0;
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
    buckets = calloc(BUCKETS, sizeof(*buckets));
    if (!buckets) stream_fail("symbol table allocation failed");
    while (read_line())
    {
        if (!strcmp(line, "M"))
        {
            m = checked_alloc(sizeof(*m));
            m->entries = NULL;
            m->index = count++;
            m->selected = 0;
            m->next = NULL;
            if (last)
                last->next = m;
            else
                first = m;
            last = m;
            continue;
        }
        if ((line[0] != 'D' && line[0] != 'U') || line[1] != '\t' || !line[2])
            stream_fail("invalid symbol table");
        Entry *e = checked_alloc(sizeof(*e));
        e->symbol = intern(line + 2);
        e->definition = line[0] == 'D';
        e->next = last ? last->entries : NULL;
        if (last)
            last->entries = e;
        else
            add(e);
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
    if (fflush(stdout)) stream_fail("cannot write member indices");
    return 0;
}
