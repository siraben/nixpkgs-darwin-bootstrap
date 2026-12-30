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

static void load_path(unsigned cmd, const char *name)
{
    unsigned *p = command(cmd, 12 + strlen(name) + 1);
    p[2] = 12;
    strcpy((char *)p + 12, name);
}

static void library(unsigned cmd, const char *name, unsigned current, unsigned compat)
{
    struct dylib_command *lib = command(cmd, sizeof(*lib) + strlen(name) + 1);
    lib->name = sizeof(*lib);
    lib->timestamp = 2;
    lib->current = current;
    lib->compatibility = compat;
    strcpy((char *)(lib + 1), name);
}

static size_t path_space(const char *name)
{
    size_t n = strlen(name);
    /* Leave room for a full MAXPATHLEN installation path on Darwin. */
    return pad_install_names && n < 1024 ? 1024 : n;
}

unsigned command_space(void)
{
    /* The fixed-size commands fit in 1024 bytes. Reserve the remaining
     * variable-sized strings before assigning the address of __text. */
    uint64_t size = 1024 + header_padding;
    if (dylib) size += 32 + path_space(install_name);
    for (Library *lib = libraries; lib; lib = lib->next)
        size += 32 + path_space(lib->name);
    for (unsigned i = 0; i < nrpaths; i++)
        size += 24 + path_space(rpaths[i]);
    if (size > LIMIT) fail("too many load commands", NULL);
    return size;
}

static void loader(void)
{
    if (dylib)
        library(LC_ID_DYLIB, install_name, current_version, compatibility_version);
    else
        load_path(LC_LOAD_DYLINKER, "/usr/lib/dyld");
    for (Library *lib = libraries; lib; lib = lib->next)
        library(LC_LOAD_DYLIB, lib->name, lib->current, lib->compatibility);
    for (unsigned i = 0; i < nrpaths; i++)
        load_path(LC_RPATH, rpaths[i]);
    /* Match the Intel assembler. Systems before Mojave understand
     * LC_VERSION_MIN_MACOSX but predate LC_BUILD_VERSION. */
    if (deployment < 0x0a0e00)
    {
        unsigned *version = command(LC_VERSION_MIN_MACOSX, 16);
        version[2] = deployment;
        version[3] = sdk_version;
    }
    else
    {
        unsigned *build = command(LC_BUILD_VERSION, 24);
        build[2] = PLATFORM_MACOS;
        build[3] = deployment;
        build[4] = sdk_version;
        build[5] = 0; /* No versioned Apple tools. */
    }
    if (dylib) return;
    Symbol *main = lookup("_main", 0);
    if (!main->section || address(main) < image_base + header_end ||
        address(main) >= image_base + text_end)
        fail("entry point outside __TEXT", main->name);
    uint64_t *entry = command(LC_MAIN, 24);
    entry[1] = address(main) - image_base;
    entry[2] = stack_size;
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
            if (s->hidden || (s->kind == IMPORT) != imports) continue;
            struct nlist n = {0};
            n.name = strings.size;
            string(&strings, s->name);
            if (imports)
            {
                imported++;
                n.type = N_EXT;
                n.desc = (s->ordinal << 8) | (s->required ? 0 : N_WEAK_REF);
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

/* Hash the completed page table with the UUID field still zero.
 * This gives a reproducible version-8 UUID without a second pass over
 * the program. The UUID command is first, so only page zero changes. */
static void identify(char *slots, unsigned length)
{
    char digest[HASH];
    unsigned pos = 0;
    sha256_start();
    while (pos + 64 <= length)
    {
        sha256_block(slots + pos);
        pos += 64;
    }
    sha256_finish(slots + pos, length, digest);
    digest[6] = (digest[6] & 15) | 0x80;
    digest[8] = (digest[8] & 63) | 0x80;
    memcpy(image.data + sizeof(struct header) + sizeof(struct command), digest, 16);
    hash_page(image.data, slots);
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
    h->type = dylib ? MH_DYLIB : MH_EXECUTE;
    h->size = commands.size;
    h->flags = MH_NOUNDEFS | MH_DYLDLINK | MH_TWOLEVEL |
               (dylib ? MH_NO_REEXPORTED_DYLIBS : MH_PIE);
    if (commands.size + sizeof(*h) > header_end) fail("too many load commands", NULL);
    memcpy(h + 1, commands.data, commands.size);

    if (!init_sha256()) fail("out of memory", NULL);
    char *slots = prepare_signature(image.data + limit, limit, text_end);
    char *slot = slots;
    if (dylib) put_be(image.data + limit + DIRECTORY + 84, 0);
    for (unsigned pos = 0; pos < limit; pos += PAGE)
    {
        hash_page(image.data + pos, slot);
        slot += HASH;
    }
    identify(slots, slot - slots);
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
    command(LC_UUID, 24);
    if (!dylib) segment("__PAGEZERO", 0, image_base, 0, 0, 0);
    segment("__TEXT", image_base, text_end, 0, text_end, 5);
    segment("__DATA", image_base + text_end, vm_end - text_end, text_end,
            data_end - text_end, 3);

    /* The final segment covers all loader tables and the signature.
     * Its length is only known after building those tables. */
    unsigned linkedit = commands.size;
    segment("__LINKEDIT", image_base + vm_end, 0, data_end, 0, 1);
    unsigned *info = command(LC_DYLD_INFO_ONLY, 48);
    info[2] = add_buffer(&rebase);
    info[3] = rebase.size;
    info[4] = add_buffer(&bind);
    info[5] = bind.size;
    if (dylib)
    {
        Buffer trie = {0};
        exports(&trie);
        info[10] = add_buffer(&trie);
        info[11] = trie.size;
    }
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
