/* Write a position-independent image with LC_MAIN, traditional dyld
 * fixups and an embedded ad hoc signature. No SDK headers are needed. */
#include <unistd.h>
#include <sys/stat.h>
#include "ld.h"
#include "code-directory.h"

static Buffer image, commands;

static void *command(unsigned kind, unsigned size)
{
    unsigned start = append(&commands, NULL, align_to(size, 3));
    struct command *c = (void *)(commands.data + start);
    c->kind = kind;
    c->size = commands.size - start;
    struct header *h = (void *)image.data;
    h->count++;
    return c;
}

static void segment(const char *name, uint64_t addr, uint64_t length, unsigned offset,
                    unsigned size, unsigned prot)
{
    unsigned count = 0;
    for (Output *o = sections; o; o = o->next)
        if (!strncmp(o->header.segment, name, 16)) count++;

    struct segment *s =
        command(LC_SEGMENT_64, sizeof(*s) + count * sizeof(struct section));
    strcpy(s->name, name);
    s->address = addr;
    s->vmsize = length;
    s->offset = offset;
    s->filesize = size;
    s->maxprot = s->prot = prot;
    s->count = count;
    struct section *p = (void *)(s + 1);
    for (int zeros = 0; zeros <= 1; zeros++)
        for (Output *o = sections; o; o = o->next)
            if (!strncmp(o->header.segment, name, 16) &&
                (o->header.flags == S_ZEROFILL) == zeros)
                *p++ = o->header;
}

static void loader(void)
{
    const char *dyld = "/usr/lib/dyld";
    unsigned *path = command(LC_LOAD_DYLINKER, 12 + strlen(dyld) + 1);
    path[2] = 12;
    strcpy((char *)path + 12, dyld);

    const char *system = "/usr/lib/libSystem.B.dylib";
    unsigned *lib = command(LC_LOAD_DYLIB, 24 + strlen(system) + 1);
    lib[2] = 24;
    lib[3] = 2;
    lib[4] = lib[5] = 1 << 16;
    strcpy((char *)lib + 24, system);

    unsigned *version = command(LC_VERSION_MIN_MACOSX, 16);
    version[2] = deployment;
    version[3] = 0x0e0400; /* SDK 14.4 */
    Symbol *main = lookup("_main", 0);
    if (!main->section || address(main) < BASE + header_end ||
        address(main) >= BASE + text_end)
        fail("entry point outside __TEXT", main->name);
    uint64_t *entry = command(LC_MAIN, 24);
    entry[1] = address(main) - BASE;
}

static unsigned add_buffer(Buffer *b)
{
    if (!b->size) return 0;
    unsigned start = append(&image, b->data, b->size);
    append(&image, NULL, align_to(image.size, 3) - image.size);
    return start;
}

/* Mach-O's dynamic symbol table partitions the nlist array into locals,
 * external definitions and imports. We only need the latter two groups. */
static void symbols(void)
{
    Buffer names = {0}, strings = {0};
    byte(&strings, 0);
    unsigned defined = 0, imported = 0;
    for (int imports = 0; imports <= 1; imports++)
    {
        for (Symbol *s = globals; s; s = s->next)
        {
            if ((s->kind == IMPORT) != imports) continue;
            struct nlist n = {0};
            n.name = strings.size;
            string(&strings, s->name);
            if (imports)
            {
                imported++;
                n.type = N_EXT;
                n.desc = 0x100 | (s->required ? 0 : N_WEAK_REF);
            }
            else
            {
                defined++;
                n.type = N_EXT | (s->section ? N_SECT : N_ABS);
                if (s->section) n.section = s->section->output->index;
                n.value = address(s);
            }
            append(&names, &n, sizeof(n));
        }
    }
    struct symtab *tab = command(LC_SYMTAB, sizeof(*tab));
    tab->symbols = add_buffer(&names);
    tab->count = defined + imported;
    tab->strings = add_buffer(&strings);
    tab->size = image.size - tab->strings;
    unsigned *dyn = command(LC_DYSYMTAB, 80);
    dyn[5] = dyn[6] = defined;
    dyn[7] = imported;
}

static void sign_image(unsigned limit, unsigned size)
{
    unsigned *sig = command(LC_CODE_SIGNATURE, 16);
    sig[2] = limit;
    sig[3] = size;
    struct header *h = (void *)image.data;
    h->magic = MH_MAGIC_64;
    h->cpu = CPU_X86_64;
    h->subtype = 3;
    h->type = MH_EXECUTE;
    h->size = commands.size;
    h->flags = MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL | MH_PIE;
    if (commands.size + sizeof(*h) > header_end) fail("too many load commands", NULL);
    memcpy(h + 1, commands.data, commands.size);

    if (!init_sha256()) fail("out of memory", NULL);
    char *slot = prepare_signature(image.data + limit, limit, text_end);
    for (unsigned pos = 0; pos < limit; pos += PAGE)
    {
        hash_page(image.data + pos, slot);
        slot += HASH;
    }
}

static void publish(void)
{
    /* Replacing the inode also keeps the previous signature and executable
     * intact if writing this image fails, or another process is using it. */
    char *tmp = join(output_path, ".", "XXXXXX");
    int fd = mkstemp(tmp);
    if (fd < 0) fail("cannot create", output_path);
    unsigned pos = 0;
    while (pos < image.size)
    {
        long n = write(fd, image.data + pos, image.size - pos);
        if (n <= 0) break;
        pos += n;
    }
    if (pos != image.size || fchmod(fd, 0755) || close(fd) || rename(tmp, output_path))
    {
        unlink(tmp);
        fail("cannot write", output_path);
    }
}

void emit(void)
{
    append(&image, NULL, data_end);
    relocate(image.data);
    segment("__PAGEZERO", 0, BASE, 0, 0, 0);
    segment("__TEXT", BASE, text_end, 0, text_end, 5);
    segment("__DATA", BASE + text_end, vm_end - text_end, text_end, data_end - text_end,
            3);

    /* The fourth segment covers all loader tables and the signature.
     * Its length is only known after building those tables. */
    unsigned linkedit = commands.size;
    segment("__LINKEDIT", BASE + vm_end, 0, data_end, 0, 1);
    unsigned *info = command(LC_DYLD_INFO_ONLY, 48);
    info[2] = add_buffer(&rebase);
    info[3] = rebase.size;
    info[4] = add_buffer(&bind);
    info[5] = bind.size;
    symbols();
    loader();

    unsigned limit = align_to(image.size, 12);
    unsigned size = 128 + limit / PAGE * HASH;
    append(&image, NULL, limit - image.size + size);
    struct segment *seg = (void *)(commands.data + linkedit);
    seg->filesize = image.size - data_end;
    seg->vmsize = align_to(seg->filesize, 12);
    sign_image(limit, size);
    if (map_path)
    {
        FILE *map = fopen(map_path, "w");
        if (!map) fail("cannot open map", map_path);
        for (Object *o = objects; o; o = o->next)
            if (o->selected) fprintf(map, "%s\n", o->path);
        if (ferror(map) || fclose(map)) fail("cannot write map", map_path);
    }
    publish();
}
