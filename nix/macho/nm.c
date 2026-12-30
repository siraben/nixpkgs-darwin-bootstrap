/* GCC builds a list of .private_extern directives from nm -pg on its
 * assembly helpers. Libtool also probes BSD nm on compiler test objects.
 * Share the linker's reader so both tools accept the same object files. */
#include <ctype.h>
#include "ld.h"

const char *program_name = "nm";

typedef struct
{
    const char *name;
    uint64_t value;
    char type;
} Entry;

static char kind(const Object *obj, const struct nlist *symbol)
{
    switch (symbol->type & N_TYPE)
    {
        case N_UNDF:
            return symbol->value ? 'c' : 'u';
        case N_ABS:
            return 'a';
        case N_SECT:
            break;
        default:
            fail("unsupported symbol type", obj->path);
    }

    if (!symbol->section || symbol->section > obj->nsections)
        fail("invalid symbol section", obj->path);
    const struct section *sec = obj->sections[symbol->section - 1].header;
    if (!strncmp(sec->segment, "__TEXT", 16) && !strncmp(sec->name, "__text", 16))
        return 't';
    if (!strncmp(sec->segment, "__DATA", 16))
    {
        if (!strncmp(sec->name, "__data", 16)) return 'd';
        if (!strncmp(sec->name, "__bss", 16)) return 'b';
    }
    return 's';
}

static int by_name(const void *a, const void *b)
{
    return strcmp(((const Entry *)a)->name, ((const Entry *)b)->name);
}

static void list(const Object *obj, int globals, int preserve)
{
    Entry *entries = allocate(obj->count, sizeof(Entry));
    unsigned count = 0;
    for (unsigned i = 0; i < obj->count; i++)
    {
        const struct nlist *symbol = &obj->names[i];
        if (symbol->type & N_STAB) continue;
        if (globals && !(symbol->type & N_EXT)) continue;
        Entry *entry = &entries[count++];
        entry->name = obj->strings + symbol->name;
        entry->value = symbol->value;
        entry->type = kind(obj, symbol);
        if (symbol->type & N_EXT) entry->type = toupper(entry->type);
    }
    if (!preserve) qsort(entries, count, sizeof(Entry), by_name);

    for (unsigned i = 0; i < count; i++)
    {
        Entry *entry = &entries[i];
        if (entry->type == 'U' || entry->type == 'u')
            printf("                ");
        else
            printf("%016llx", (unsigned long long)entry->value);
        printf(" %c %s\n", entry->type, entry->name);
    }
    free(entries);
}

int main(int argc, char **argv)
{
    int globals = 0, preserve = 0, i = 1;
    for (; i < argc && argv[i][0] == '-'; i++)
    {
        if (!strcmp(argv[i], "--"))
        {
            i++;
            break;
        }
        for (const char *p = argv[i] + 1; *p; p++)
        {
            if (*p == 'g')
                globals = 1;
            else if (*p == 'p')
                preserve = 1;
            else if (*p != 'B')
                fail("unsupported option", argv[i]);
        }
    }
    if (i == argc) fail("usage: nm [-Bpg] file ...", NULL);
    int multiple = argc - i > 1;
    for (; i < argc; i++)
        add_file(argv[i]);
    for (Object *obj = objects; obj; obj = obj->next)
    {
        if (multiple || !obj->selected) printf("\n%s:\n", obj->path);
        list(obj, globals, preserve);
    }
    return fflush(stdout) != 0;
}
