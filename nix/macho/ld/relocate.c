/* Apply the x86_64 relocations described by mach-o/x86_64/reloc.h.
 * External records name a symbol. A local record names a section whose
 * old address the assembler already included in the addend. */
#include "ld.h"

Buffer rebase, bind;

void uleb(Buffer *b, uint64_t n)
{
    while (n >= 128)
    {
        byte(b, 0x80 | (n & 127));
        n >>= 7;
    }
    byte(b, n);
}

static void sleb(Buffer *b, int64_t n)
{
    while (n < -64 || n > 63)
    {
        byte(b, 0x80 | (n & 127));
        n >>= 7;
    }
    byte(b, n & 127);
}

/* __DATA is segment two for an executable. Libraries omit __PAGEZERO
 * so their __DATA is segment one. Bind each import to its provider. */
static void pointer(char *image, unsigned pos, Symbol *s, uint64_t value)
{
    if (pos < text_end) fail("absolute pointer in read-only text", NULL);
    if (s && s->kind == IMPORT)
    {
        if (s->ordinal < 16)
            byte(&bind, 0x10 | s->ordinal);
        else
        {
            byte(&bind, 0x20);
            uleb(&bind, s->ordinal);
        }
        byte(&bind, 0x40 | !s->required);
        string(&bind, s->name);
        byte(&bind, 0x51); /* pointer */
        byte(&bind, 0x60);
        sleb(&bind, value);
        byte(&bind, dylib ? 0x71 : 0x72);
        uleb(&bind, pos - text_end);
        byte(&bind, 0x90); /* bind once */
        value = 0;
    }
    else if (!s || s->kind != ABSOLUTE)
    {
        byte(&rebase, 0x11); /* pointer */
        byte(&rebase, dylib ? 0x21 : 0x22);
        uleb(&rebase, pos - text_end);
        byte(&rebase, 0x51); /* rebase once */
    }
    memcpy(image + pos, &value, 8);
}

static uint64_t delta(Input *in)
{
    if (!in->output) fail("reference into discarded section", NULL);
    return in->output->header.address + in->offset - in->header->address;
}

static uint64_t value(Object *obj, unsigned info, Symbol *s)
{
    if (s) return address(s);
    unsigned number = info & 0xffffff;
    if (!number || number > obj->nsections) fail("bad section reference", obj->path);
    return delta(&obj->sections[number - 1]);
}

static void relative(char *where, uint64_t result, const char *path)
{
    int32_t word = result;
    if ((int64_t)result != word) fail("relative offset out of range", path);
    memcpy(where, &word, 4);
}

static void fix_section(char *image, Object *obj, Input *in)
{
    unsigned start = in->output->header.offset + in->offset;
    memcpy(image + start, in->bytes, in->header->size);
    for (unsigned i = 0; i < in->header->count; i++)
    {
        const struct relocation *r = &in->relocs[i];
        unsigned info = r->info;
        unsigned kind = info >> 28;
        unsigned width = 1U << ((info >> 25) & 3);
        int pc = (info >> 24) & 1;
        if (width < 4 || in->header->size < width ||
            r->offset > in->header->size - width)
            fail("bad relocation width or offset", obj->path);
        unsigned pos = start + r->offset;
        Symbol *s = target(obj, info);
        uint64_t dest = value(obj, info, s);
        uint64_t addend = 0;
        memcpy(&addend, image + pos, width);

        /* A difference is encoded as two records for the same field:
         * SUBTRACTOR names the subtrahend, UNSIGNED the minuend. */
        if (kind == SUBTRACTOR)
        {
            if (++i >= in->header->count || pc || !s || s->kind == IMPORT)
                fail("invalid subtractor", obj->path);
            const struct relocation *pair = &in->relocs[i];
            unsigned other = pair->info;
            if (pair->offset != r->offset || (other >> 28) != UNSIGNED ||
                ((info ^ other) & 0x07000000))
                fail("bad relocation pair", obj->path);
            Symbol *t = target(obj, other);
            if (t && t->kind == IMPORT) fail("difference with import", t->name);
            uint64_t diff = value(obj, other, t) - dest;
            if (width == 4)
                relative(image + pos, diff + (int32_t)addend, obj->path);
            else
            {
                diff += addend;
                memcpy(image + pos, &diff, 8);
            }
        }
        else if (kind == UNSIGNED)
        {
            if (pc || width != 8) fail("expected an absolute pointer", obj->path);
            pointer(image, pos, s, dest + addend);
        }
        else
        {
            if (!pc || width != 4 || kind > SIGNED_4)
                fail("unsupported Intel relocation", obj->path);
            /* SIGNED_1, _2 and _4 already carry the adjustment for the
             * bytes following the displacement (e.g. an immediate). */
            if (kind == GOT || kind == GOT_LOAD)
                dest = pointers->header.address + s->got - 1;
            else if (kind == BRANCH && s && s->kind == IMPORT)
                dest = stubs->header.address + s->stub - 1;
            else if (s && s->kind == IMPORT)
                fail("direct reference to import", s->name);
            uint64_t origin = s ? image_base + pos + 4 : delta(in);
            relative(image + pos, dest - origin + (int32_t)addend, obj->path);
        }
    }
}

void relocate(char *image)
{
    for (Object *obj = objects; obj; obj = obj->next)
    {
        if (!obj->selected) continue;
        for (unsigned i = 0; i < obj->nsections; i++)
        {
            Input *in = &obj->sections[i];
            if (in->output && in->bytes) fix_section(image, obj, in);
        }
    }
    for (Symbol *s = cells; s; s = s->next_cell)
    {
        unsigned cell = pointers->header.offset + s->got - 1;
        pointer(image, cell, s, address(s));
        if (!s->stub) continue;
        unsigned stub = stubs->header.offset + s->stub - 1;
        image[stub] = 0xff;
        image[stub + 1] = 0x25; /* jmp *disp32(%rip) */
        relative(image + stub + 2, (int64_t)cell - stub - 6, s->name);
    }
    if (bind.size) byte(&bind, 0);
    if (rebase.size) byte(&rebase, 0);
}
