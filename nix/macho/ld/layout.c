/* Order the file as load commands, executable bytes, writable bytes and
 * link-edit tables. Zero-fill sections occupy memory only, at the end of
 * __DATA. Group like sections without changing the order of initializers. */
#include "ld.h"

Output *sections, *pointers, *stubs;
unsigned header_end, text_end, data_end, vm_end;
Symbol *cells;
static Input common;

static Output *section(const char *segment, const char *name, unsigned flags)
{
    Output **p = &sections;
    while (*p)
    {
        struct section *h = &(*p)->header;
        if (!strncmp(h->name, name, 16) && !strncmp(h->segment, segment, 16))
        {
            if ((h->flags & 255) != (flags & 255))
                fail("conflicting section types", NULL);
            return *p;
        }
        p = &(*p)->next;
    }
    Output *out = allocate(1, sizeof(Output));
    *p = out;
    strncpy(out->header.name, name, 16);
    strncpy(out->header.segment, segment, 16);
    out->header.flags = flags;
    return out;
}

static unsigned reserve(Output *out, unsigned size, unsigned align)
{
    struct section *h = &out->header;
    unsigned offset = align_to(h->size, align);
    unsigned limit = h->flags == S_ZEROFILL ? VM_LIMIT : LIMIT;
    if (offset > limit || size > limit - offset) fail("section too large", NULL);
    h->size = offset + size;
    if (h->align < align) h->align = align;
    return offset;
}

Symbol *target(Object *obj, unsigned info)
{
    unsigned i = info & 0xffffff;
    if (!(info & (1 << 27))) return NULL;
    if (i >= obj->count || !obj->symbols[i]) fail("bad symbol reference", obj->path);
    return obj->symbols[i];
}

/* An indirect load and a call can share one non-lazy pointer. Calls jump
 * to a six-byte RIP-relative stub. A GOT reference goes to the slot itself. */
static void count_pointers(Object *obj, Input *in)
{
    for (unsigned i = 0; i < in->header->count; i++)
    {
        unsigned info = in->relocs[i].info;
        unsigned kind = info >> 28;
        if (kind != BRANCH && kind != GOT && kind != GOT_LOAD) continue;
        Symbol *s = target(obj, info);
        if (kind == BRANCH && (!s || s->kind != IMPORT)) continue;
        if (!s) fail("GOT reference without a symbol", obj->path);
        if (!s->got)
        {
            if (!pointers) pointers = section("__DATA", "__got", 0);
            s->got = reserve(pointers, 8, 3) + 1;
            s->next_cell = cells;
            cells = s;
        }
        if (kind == BRANCH && !s->stub)
        {
            if (!stubs)
                stubs = section("__TEXT", "__stubs",
                                S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS);
            s->stub = reserve(stubs, 6, 1) + 1;
        }
    }
}

static void collect(Object *obj, Input *in)
{
    const struct section *s = in->header;
    if (s->flags & S_ATTR_DEBUG) return;
    int text = !strncmp(s->segment, "__TEXT", 16);
    if (!text && strncmp(s->segment, "__DATA", 16) &&
        strncmp(s->segment, "__DATA_CONST", 16))
        fail("unsupported segment", obj->path);
    unsigned flags = s->flags & 255;
    if (flags == S_COALESCED) flags = 0;
    if (flags > S_LITERAL_POINTERS && flags != S_16BYTE_LITERALS &&
        flags != S_MOD_INIT_FUNC_POINTERS && flags != S_MOD_TERM_FUNC_POINTERS)
        fail("unsupported section type", obj->path);
    if (flags == S_ZEROFILL && (text || s->count)) fail("bad zero-fill", obj->path);
    flags |= s->flags & (S_ATTR_PURE_INSTRUCTIONS | S_ATTR_SOME_INSTRUCTIONS);
    in->output = section(text ? "__TEXT" : "__DATA", s->name, flags);
    in->offset = reserve(in->output, s->size, s->align);
    count_pointers(obj, in);
}

static unsigned place(unsigned offset, const char *segment, int zeros, unsigned *index)
{
    for (Output *out = sections; out; out = out->next)
    {
        struct section *h = &out->header;
        if (strncmp(h->segment, segment, 16) || ((h->flags == S_ZEROFILL) != zeros))
            continue;
        offset = align_to(offset, h->align);
        unsigned limit = zeros ? VM_LIMIT : LIMIT;
        if (offset > limit || h->size > limit - offset) fail("image too large", NULL);
        out->index = ++*index;
        h->address = image_base + offset;
        if (!zeros) h->offset = offset;
        offset += h->size;
    }
    return offset;
}

void layout(void)
{
    for (Object *obj = objects; obj; obj = obj->next)
    {
        if (!obj->selected) continue;
        for (unsigned j = 0; j < obj->nsections; j++)
            collect(obj, &obj->sections[j]);
    }
    for (Symbol *s = globals; s; s = s->next)
    {
        if (s->kind != COMMON) continue;
        if (!common.output) common.output = section("__DATA", "__common", S_ZEROFILL);
        s->section = &common;
        s->value = reserve(common.output, s->value, s->align);
        s->kind = DEFINED;
    }

    unsigned index = 0, count = 0;
    for (Output *out = sections; out; out = out->next)
        count++;
    if (count > 255) fail("too many sections", NULL);
    header_end = align_to(command_space() + count * sizeof(struct section), 12);
    text_end = align_to(place(header_end, "__TEXT", 0, &index), 12);
    data_end = align_to(place(text_end, "__DATA", 0, &index), 12);
    vm_end = align_to(place(data_end, "__DATA", 1, &index), 12);
}
