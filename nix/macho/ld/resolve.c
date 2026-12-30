/* Local references keep the object's own symbol. All external references
 * point to one entry, even if the definition is in a later archive. */
#include "ld.h"

#define BUCKETS 16384
static Symbol *buckets[BUCKETS];
Symbol *globals;

Symbol *lookup(const char *name, int create)
{
    unsigned h = 0;
    for (const char *p = name; *p; p++)
        h = 33 * h + (unsigned char)*p;
    Symbol **bucket = &buckets[h % BUCKETS];
    for (Symbol *s = *bucket; s; s = s->chain)
        if (!strcmp(name, s->name)) return s;
    if (!create) return NULL;
    Symbol *s = allocate(1, sizeof(Symbol));
    s->name = name;
    s->chain = *bucket;
    *bucket = s;
    s->next = globals;
    globals = s;
    return s;
}

static void define(Object *obj, Symbol *s, const struct nlist *n)
{
    unsigned type = n->type & N_TYPE;
    if (type == N_UNDF && !n->value)
    {
        if (!(n->desc & N_WEAK_REF)) s->required = 1;
        return;
    }
    /* A common definition reserves space, unless a real definition wins.
     * Its size and alignment are the maxima over all declarations. */
    if (type == N_UNDF)
    {
        if (s->kind == MISSING || s->kind == COMMON)
        {
            unsigned align = (n->desc >> 8) & 15;
            if (n->value > LIMIT) fail("common symbol too large", s->name);
            if (s->value < n->value) s->value = n->value;
            if (s->align < align) s->align = align;
            s->kind = COMMON;
        }
        return;
    }
    if (type != N_SECT && type != N_ABS) fail("unsupported symbol", s->name);
    if (s->kind == DEFINED || s->kind == ABSOLUTE)
    {
        if (n->desc & N_WEAK_DEF) return;
        if (!s->weak) fail("duplicate definition", s->name);
    }
    s->weak = n->desc & N_WEAK_DEF;
    s->hidden = n->type & N_PEXT;
    s->owner = obj;
    s->value = n->value;
    s->section = NULL;
    s->kind = ABSOLUTE;
    if (type == N_SECT)
    {
        if (!n->section || n->section > obj->nsections)
            fail("invalid symbol section", obj->path);
        s->section = &obj->sections[n->section - 1];
        const struct section *h = s->section->header;
        s->value -= h->address;
        if (s->value > h->size) fail("symbol outside section", s->name);
        s->kind = DEFINED;
    }
}

static void include_object(Object *obj)
{
    obj->selected = 1;
    obj->symbols = allocate(obj->count, sizeof(Symbol *));
    for (unsigned i = 0; i < obj->count; i++)
    {
        const struct nlist *n = &obj->names[i];
        if (n->type & N_STAB) continue;
        const char *name = obj->strings + n->name;
        Symbol *s;
        if (n->type & N_EXT)
            s = lookup(name, 1);
        else
        {
            s = allocate(1, sizeof(Symbol));
            s->name = name;
        }
        obj->symbols[i] = s;
        define(obj, s, n);
    }
}

static int needed(Object *obj)
{
    for (unsigned i = 0; i < obj->count; i++)
    {
        const struct nlist *n = &obj->names[i];
        if ((n->type & (N_STAB | N_EXT)) != N_EXT) continue;
        if (!(n->type & N_TYPE) && !n->value) continue;
        Symbol *s = lookup(obj->strings + n->name, 0);
        if (s && s->kind == MISSING && s->required) return 1;
    }
    return 0;
}

Library *libraries;

Library *load_library(const char *name)
{
    Library **p = &libraries;
    unsigned ordinal = 1;
    for (; *p; p = &(*p)->next)
    {
        if (!strcmp((*p)->name, name)) return *p;
        ordinal++;
    }
    if (ordinal > 253) fail("too many libraries", name);
    Library *lib = allocate(1, sizeof(*lib));
    lib->name = join(name, "", "");
    lib->current = lib->compatibility = 1 << 16;
    lib->ordinal = ordinal;
    *p = lib;
    return lib;
}

void resolve(void)
{
    Symbol *entry = dylib ? NULL : lookup("_main", 1);
    if (entry) entry->required = 1;
    for (Object *obj = objects; obj; obj = obj->next)
        if (obj->selected) include_object(obj);

    /* boot-ar needs no ranlib index. Repeat until the last member pulled
     * in has introduced no further references, including to earlier ones. */
    int changed;
    do
    {
        changed = 0;
        for (Object *obj = objects; obj; obj = obj->next)
        {
            if (!obj->selected && !obj->library && needed(obj))
            {
                include_object(obj);
                changed = 1;
            }
        }
    } while (changed);

    if (entry && entry->kind != DEFINED) fail("missing entry point", entry->name);
    /* An explicit library takes precedence over an SDK reexport. */
    for (Object *obj = objects; obj; obj = obj->next)
    {
        if (!obj->library) continue;
        Library *lib = load_library(obj->install_name);
        lib->current = obj->library->current;
        lib->compatibility = obj->library->compatibility;
        for (unsigned i = 0; i < obj->count; i++)
        {
            const struct nlist *n = &obj->names[i];
            if ((n->type & (N_STAB | N_EXT | N_PEXT)) != N_EXT ||
                (n->type & N_TYPE) == N_UNDF)
                continue;
            Symbol *s = lookup(obj->strings + n->name, 0);
            if (s && s->kind == MISSING)
            {
                s->kind = IMPORT;
                s->ordinal = lib->ordinal;
            }
        }
    }
    for (unsigned i = 0; i < ninterfaces; i++)
        import_tbd(interfaces[i]);
    /* dyld initializes libSystem even for a self-contained main. */
    load_library("/usr/lib/libSystem.B.dylib");
    int missing = 0;
    for (Symbol *s = globals; s; s = s->next)
    {
        if (s->kind != MISSING) continue;
        if (!strcmp(s->name, dylib ? "__mh_dylib_header" : "__mh_execute_header") ||
            !strcmp(s->name, "___dso_handle"))
        {
            s->kind = DEFINED;
            s->value = image_base;
            s->hidden = 1;
        }
        else if (s->required)
        {
            fprintf(stderr, "ld: undefined symbol: %s\n", s->name);
            missing++;
        }
        else
            s->kind = ABSOLUTE; /* unresolved weak reference */
    }
    if (missing) exit(1);
}

uint64_t address(Symbol *sym)
{
    if (!sym->section) return sym->value;
    if (!sym->section->output) fail("discarded section", sym->name);
    return sym->section->output->header.address + sym->section->offset + sym->value;
}
