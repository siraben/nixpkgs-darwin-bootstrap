/* Turn TinyCC's ELF64 objects into the M1 that our linker understands.
 *
 *   elf64-to-m1 [--prefix NAME] input.o [output.M1]
 *   elf64-to-m1 [--prefix NAME] --split input.o code.M1 data.M1
 *   elf64-to-m1 --symbols input.o
 *
 * The link is a concatenation of text fragments followed by data fragments.
 * ELF refers to an address by section, offset and addend. M1 uses labels.
 * Index the few interesting offsets first. Then walk each section once,
 * printing the labels, replacing relocation fields and copying plain bytes.
 *
 * This is the M2-Planet subset of C. Its int is a machine word on AMD64.
 * Spell out the file layout instead of depending on a host ELF header.
 */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define ELF_HEADER 64
#define SECTION_HEADER 64
#define SYMBOL 24
#define RELA 24

struct symbol
{
    char *name;
    int index;
    int local;
    int section;
    int value;
    int size;
};

/* A byte can define several labels, but can start only one relocation.
 * At a marked offset the labels come first. Type zero denotes a label. */
struct event
{
    struct event *next;
    struct symbol *sym;
    int addend;
    int type;
};

struct region
{
    int index;
    int size;
    int align;
    char *bytes;
    struct event **marks;
};

char *image;
int image_size;
char *sections;
int section_count;
char *names;
int name_bytes;
char *symbols;
int symbol_count;
char *strings;
int string_bytes;
struct symbol **table;
struct region *text;
struct region *data;
struct region *bss;
char *prefix;

void fail(char *message)
{
    fputs("elf64-to-m1: ", stderr);
    fputs(message, stderr);
    fputs("\n", stderr);
    exit(1);
}

void *allocate(int count, int size)
{
    void *block = calloc(count, size);
    if (NULL == block) fail("out of memory");
    return block;
}

/* M2libc rounds each allocation up to at least 256 bytes. Pack the
 * fixed-size symbol and event records into blocks. Both kinds contain
 * only machine words and pointers and live until conversion ends. */
#define CHUNK 65536
char *pool;
int remaining;

void *record(int size)
{
    if (size > remaining)
    {
        pool = allocate(CHUNK, 1);
        remaining = CHUNK;
    }
    remaining = remaining - size;
    return pool + remaining;
}

int u16(char *p) { return (p[0] & 255) + ((p[1] & 255) << 8); }

/* Signed fields, including the displacement beside a trailing immediate. */
int i32(char *p)
{
    int high = u16(p + 2);
    if (high >= 32768) high = high - 65536;
    return (high * 65536) + u16(p);
}

/* The chain emits small objects with signed 32-bit offsets and addends.
 * Reject larger fields instead of silently truncating them. */
int word(char *p)
{
    int low = i32(p);
    int high = i32(p + 4);
    if (low < 0)
    {
        if (high != -1) fail("addend out of range");
    }
    else if (high != 0)
        fail("offset out of range");
    return low;
}

char *slice(int start, int size)
{
    if (start < 0) fail("negative offset");
    if (size < 0) fail("negative size");
    if (start > image_size - size) fail("truncated object");
    return image + start;
}

void load(char *path)
{
    int fd = open(path, O_RDONLY, 0);
    if (fd < 0) fail("cannot open input");
    image_size = lseek(fd, 0, SEEK_END);
    if (image_size < ELF_HEADER) fail("missing ELF header");
    if (image_size > 536870912) fail("object too large");
    if (lseek(fd, 0, SEEK_SET) != 0) fail("cannot rewind input");
    image = allocate(image_size, 1);
    int pos = 0;
    while (pos < image_size)
    {
        int n = read(fd, image + pos, image_size - pos);
        if (n <= 0) fail("cannot read input");
        pos = pos + n;
    }
    close(fd);
}

char *section_bytes(char *header)
{
    return slice(word(header + 24), word(header + 32));
}

char *section(int index)
{
    if (index < 0) fail("negative section index");
    if (index >= section_count) fail("invalid section index");
    return sections + (index * SECTION_HEADER);
}

void check_strings(char *str, int size)
{
    if (size < 1) fail("empty string table");
    if (str[size - 1] != 0) fail("unterminated string table");
}

int find_section(char *wanted)
{
    int i = 1;
    while (i < section_count)
    {
        int name = i32(section(i));
        if (name < 0) fail("negative section name offset");
        if (name >= name_bytes) fail("invalid section name offset");
        if (strcmp(names + name, wanted) == 0) return i;
        i = i + 1;
    }
    return 0;
}

void parse_object()
{
    if (i32(image) != 0x464c457f) fail("expected ELF magic");
    if (u16(image + 4) != 258) fail("expected little-endian ELF64");
    if (u16(image + 16) != 1) fail("expected a relocatable object");
    if (u16(image + 18) != 62) fail("expected AMD64");
    if (u16(image + 58) != SECTION_HEADER) fail("bad section header size");
    section_count = u16(image + 60);
    sections = slice(word(image + 40), section_count * SECTION_HEADER);
    char *header = section(u16(image + 62));
    names = section_bytes(header);
    name_bytes = word(header + 32);
    check_strings(names, name_bytes);

    int index = find_section(".symtab");
    if (index == 0) fail("missing symbol table");
    header = section(index);
    symbols = section_bytes(header);
    int size = word(header + 32);
    if (size % SYMBOL != 0) fail("truncated symbol table");
    symbol_count = size / SYMBOL;
    header = section(i32(header + 40));
    strings = section_bytes(header);
    string_bytes = word(header + 32);
    check_strings(strings, string_bytes);
}

struct symbol *read_symbol(int index)
{
    char *entry = symbols + (index * SYMBOL);
    int name = i32(entry);
    if (name < 0) fail("negative symbol name offset");
    if (name >= string_bytes) fail("invalid symbol name offset");
    struct symbol *sym = record(sizeof(struct symbol));
    sym->name = strings + name;
    sym->index = index;
    sym->local = ((entry[4] & 240) == 0);
    sym->section = u16(entry + 6);
    sym->value = word(entry + 8);
    sym->size = word(entry + 16);
    return sym;
}

/* --symbols feeds archive selection. It needs the original ELF names. */
void list_symbols()
{
    int i = 0;
    while (i < symbol_count)
    {
        struct symbol *sym = read_symbol(i);
        i = i + 1;
        if (sym->local) continue;
        if (sym->name[0] == 0) continue;
        if (sym->section == 0)
            fputs("U\t", stdout);
        else
            fputs("D\t", stdout);
        fputs(sym->name, stdout);
        fputs("\n", stdout);
    }
}

struct region *region(char *name, int zero_fill)
{
    struct region *r = allocate(1, sizeof(struct region));
    int index = find_section(name);
    if (index == 0) return r;
    char *header = section(index);
    r->index = index;
    r->size = word(header + 32);
    if (r->size < 0) fail("negative section size");
    if (r->size > 134217728) fail("section too large");
    r->align = word(header + 48);
    if (r->align < 0) fail("negative alignment");
    if (r->align > 1048576) fail("section alignment too large");
    if ((r->align & (r->align - 1)) != 0) fail("invalid section alignment");
    if (!zero_fill) r->bytes = section_bytes(header);
    /* A pointer one past the data can still have a label. */
    r->marks = allocate(r->size + 1, sizeof(struct event *));
    return r;
}

void mark(struct region *r, int pos, struct symbol *sym, int delta, int type)
{
    struct event **marks = r->marks;
    struct event *entry = record(sizeof(struct event));
    entry->sym = sym;
    entry->addend = delta;
    entry->type = type;
    entry->next = marks[pos];
    marks[pos] = entry;
}

void label(struct region *r, struct symbol *sym, int delta)
{
    int pos = sym->value + delta;
    if (pos < 0) return;
    if (pos > r->size) return;
    mark(r, pos, sym, delta, 0);
}

/* Another object can point inside a global. TinyCC's assembler often
 * omits .size for data. Provide the common field offsets explicitly.
 * m1-to-hex2 handles other offsets requested at the final link. */
void field_labels(struct region *r, struct symbol *sym)
{
    if (sym->local) return;
    /* Preserve the original converter's labels for pointer fields and
     * the two far structure offsets used by the GCC bootstrap. */
    int limit = 0x500;
    int stop = 0x40;
    if (r == text)
    {
        limit = sym->size;
        stop = 0x300;
    }
    if (limit > 1) label(r, sym, 1);
    if (limit > 2) label(r, sym, 2);
    if (limit > 0x40c) label(r, sym, 0x40c);
    if (limit > 0x4d0) label(r, sym, 0x4d0);
    int delta = 8;
    while (delta < stop)
    {
        if (delta >= limit) break;
        label(r, sym, delta);
        delta = delta + 8;
    }
}

#define ABS64 1
#define PC32 2
#define PLT32 4
#define GOTPCREL 9
#define ABS32 10
#define ABS32S 11
#define GOTPCRELX 41
#define REX_GOTPCRELX 42

int absolute(int type)
{
    return (type == ABS64) || (type == ABS32) || (type == ABS32S);
}

int got_load(int type)
{
    return (type == GOTPCREL) || (type == GOTPCRELX) || (type == REX_GOTPCRELX);
}

void relocate(struct region *r, char *entry)
{
    int pos = word(entry);
    int type = i32(entry + 8);
    int index = i32(entry + 12);
    int addend = word(entry + 16);
    if (index < 0) fail("negative relocation symbol");
    if (index >= symbol_count) fail("invalid relocation symbol");
    if (pos < 0) fail("negative relocation offset");
    int width = 4;
    if (type == ABS64) width = 8;
    if (pos > r->size - width) fail("relocation outside section");

    /* The image is static. Replace a load from the global offset table
     * with the address of the symbol itself (mov becomes lea). */
    if (got_load(type))
    {
        char *code = r->bytes;
        int lea = 0x8d;
        if (pos < 2) fail("missing GOT instruction");
        if ((code[pos - 2] & 255) == 0x8b)
            code[pos - 2] = lea;
        else if ((code[pos - 1] & 255) == 0x8b)
            code[pos - 1] = lea;
    }
    else if ((type != PC32) && (type != PLT32))
    {
        if (!absolute(type)) fail("unsupported relocation");
    }

    /* ELF takes the field address as the base of a PC-relative value.
     * hex2 uses the end of that four-byte field. */
    if (!absolute(type)) addend = addend + 4;
    struct symbol *sym = table[index];
    struct event **marks = r->marks;
    struct event *head = marks[pos];
    if (head != NULL)
    {
        if (head->type != 0) fail("duplicate relocation");
    }
    mark(r, pos, sym, addend, type);
}

void map_relocations(struct region *r, char *name, int definitions)
{
    int index = find_section(name);
    if (index == 0) return;
    if (r->index == 0) fail("missing relocated section");
    char *header = section(index);
    if (i32(header + 44) != r->index) fail("relocation section mismatch");
    char *entries = section_bytes(header);
    int size = word(header + 32);
    if (size % RELA != 0) fail("truncated relocation table");
    while (size > 0)
    {
        size = size - RELA;
        char *entry = entries + size;
        if (!definitions)
            relocate(r, entry);
        else
        {
            struct symbol *sym = table[i32(entry + 12)];
            int delta = word(entry + 16);
            if (r == text)
            {
                if (!absolute(i32(entry + 8))) delta = delta + 4;
            }
            if (delta == 0) continue;
            if (sym->section == 0) continue;
            if (sym->section == data->index) label(data, sym, delta);
            if (sym->section == bss->index) label(bss, sym, delta);
        }
    }
}

void index_object()
{
    text = region(".text", 0);
    if (text->index == 0) fail("missing text");
    data = region(".data", 0);
    bss = region(".bss", 1);
    table = allocate(symbol_count, sizeof(struct symbol *));
    int i = 0;
    while (i < symbol_count)
    {
        table[i] = read_symbol(i);
        i = i + 1;
    }

    /* Prepend events in reverse order. This preserves the symbol table
     * order of aliases and keeps the relocation after all definitions. */
    map_relocations(text, ".rela.text", 0);
    map_relocations(data, ".rela.data", 0);
    struct symbol *sym;
    while (i > 0)
    {
        i = i - 1;
        sym = table[i];
        if (sym->section == 0) continue;
        if (sym->name[0] == 0) continue;
        if (sym->section == data->index) field_labels(data, sym);
        if (sym->section == bss->index) field_labels(bss, sym);
    }
    map_relocations(data, ".rela.data", 1);
    map_relocations(text, ".rela.text", 1);
    i = symbol_count;
    while (i > 0)
    {
        i = i - 1;
        sym = table[i];
        if (sym->section == 0) continue;
        if (sym->name[0] == 0) continue;
        if (sym->section == text->index)
        {
            field_labels(text, sym);
            label(text, sym, 0);
        }
        if (sym->section == data->index) label(data, sym, 0);
        if (sym->section == bss->index) label(bss, sym, 0);
    }
}

/* M1 output is mostly six-byte literals. Keep system calls independent
 * of the token count, including for very large generated GCC sources. */
char *buffer;
char *digits;
int used;
int output_fd;

void drain()
{
    int pos = 0;
    while (pos < used)
    {
        int n = write(output_fd, buffer + pos, used - pos);
        if (n <= 0) fail("cannot write output");
        pos = pos + n;
    }
    used = 0;
}

void emit(int c)
{
    if (used == CHUNK) drain();
    buffer[used++] = c;
}

void string(char *s)
{
    while (*s)
        emit(*s++);
}

void literal(int value)
{
    if (used > CHUNK - 6) drain();
    char *p = buffer + used;
    p[0] = '!';
    p[1] = '0';
    p[2] = 'x';
    p[3] = digits[(value >> 4) & 15];
    p[4] = digits[value & 15];
    p[5] = ' ';
    used = used + 6;
}

void number(int n, int base)
{
    if (n < 0) fail("negative label offset");
    if (n >= base) number(n / base, base);
    emit(digits[n % base]);
}

int name_byte(int c)
{
    if ((c >= 'a') && (c <= 'z')) return 1;
    if ((c >= 'A') && (c <= 'Z')) return 1;
    if ((c >= '0') && (c <= '9')) return 1;
    return c == '_';
}

void name_of(struct symbol *sym, int addend)
{
    if (sym->local) string(prefix);
    char *name = sym->name;
    int leading_digit = (name[0] >= '0') && (name[0] <= '9');
    int escape = leading_digit;
    int i = 0;
    while (name[i] != 0)
    {
        if (!name_byte(name[i])) escape = 1;
        i = i + 1;
    }
    if (escape)
    {
        string("ELF_");
        if (leading_digit) string("L_");
        i = 0;
        while (name[i] != 0)
        {
            if (name_byte(name[i]))
                emit(name[i]);
            else
                emit('_');
            i = i + 1;
        }
    }
    else
        string(name);

    /* Local labels need both the object namespace and the symbol number.
     * Offsets are relative to the symbol, even in its defining object. */
    if (sym->local)
    {
        emit('_');
        number(sym->index, 10);
    }
    if (addend != 0)
    {
        string("_plus_");
        number(addend, 16);
    }
}

void pc_label(int pos)
{
    string(prefix);
    string("Lpc");
    number(pos, 16);
}

int emit_relocation(struct region *r, int pos, struct event *e)
{
    struct symbol *sym = e->sym;
    if (absolute(e->type))
    {
        string("\n&");
        name_of(sym, e->addend);
        emit('\n');
        if (e->type == ABS64)
        {
            string("!0x00 !0x00 !0x00 !0x00 \n");
            return pos + 8;
        }
        return pos + 4;
    }

    int trailing = 0;
    if (r == text)
    {
        if ((e->type == PC32) || (e->type == PLT32))
        {
            /* Both ends in this fragment move by the same amount. */
            if (sym->section == text->index)
            {
                int disp = (sym->value + e->addend) - (pos + 4);
                literal(disp);
                literal(disp >> 8);
                literal(disp >> 16);
                literal(disp >> 24);
                return pos + 4;
            }
            /* TinyCC puts the negative length of a trailing immediate in
             * the field itself. Anchor the displacement after those bytes. */
            trailing = 0 - i32(r->bytes + pos);
            if (trailing < 0) fail("invalid trailing immediate");
            if (trailing > r->size - (pos + 4)) fail("truncated immediate");
        }
    }

    string("\n%");
    name_of(sym, e->addend);
    if (trailing != 0)
    {
        emit('>');
        pc_label(pos);
        emit('\n');
        int i = 0;
        char *after = r->bytes + (pos + 4);
        while (i < trailing)
        {
            literal(after[i]);
            i = i + 1;
        }
        string("\n:");
        pc_label(pos);
    }
    emit('\n');
    return pos + 4 + trailing;
}

void emit_region(struct region *r)
{
    if (r->size == 0) return;
    struct event **marks = r->marks;
    char *p = r->bytes;
    int pos = 0;
    while (pos <= r->size)
    {
        if (pos == r->size)
        {
            if (r != data) return;
        }
        struct event *e = marks[pos];
        while (e != NULL)
        {
            if (e->type != 0) break;
            string("\n:");
            name_of(e->sym, e->addend);
            emit('\n');
            e = e->next;
        }
        if (pos == r->size) return;
        if (e != NULL)
            pos = emit_relocation(r, pos, e);
        else
        {
            if (r == bss)
                literal(0);
            else
                literal(p[pos]);
            pos = pos + 1;
        }
    }
}

void open_output(char *path)
{
    output_fd = 1;
    if (path != NULL)
    {
        output_fd = open(path, O_CREAT | O_WRONLY | O_TRUNC, 420);
        if (output_fd < 0) fail("cannot create output");
    }
}

void close_output()
{
    drain();
    if (close(output_fd) != 0) fail("cannot close output");
}

/* The final link places all code before any data. Write the two
 * fragments directly, or separate them with markers for a single
 * M1 file. Both forms have identical bytes around the markers. */
void convert(char *path, char *data_path)
{
    index_object();
    digits = "0123456789abcdef";
    buffer = allocate(CHUNK, 1);
    open_output(path);
    emit_region(text);
    emit('\n');
    if (data_path)
    {
        close_output();
        open_output(data_path);
    }
    else
        string(":ELF_data\n:HEX2_data\n");
    emit('\n');
    emit_region(data);
    if (bss->size != 0)
    {
        int pos = data->size;
        if (bss->align > 1)
        {
            while ((pos % bss->align) != 0)
            {
                literal(0);
                pos = pos + 1;
            }
        }
        emit_region(bss);
    }
    /* As in m1-split, end the last record before the next object. */
    if (data_path)
        if (buffer[used - 1] != '\n') emit('\n');
    close_output();
}

int main(int argc, char **argv)
{
    int arg = 1;
    int listing = 0;
    int split = 0;
    prefix = "";
    while (arg < argc)
    {
        if (!strcmp(argv[arg], "--prefix"))
        {
            if (++arg == argc) fail("missing prefix");
            prefix = argv[arg];
        }
        else if (!strcmp(argv[arg], "--symbols"))
            listing = 1;
        else if (!strcmp(argv[arg], "--split"))
            split = 1;
        else
            break;
        arg++;
    }
    if (arg == argc) fail("expected an object file");
    load(argv[arg++]);
    parse_object();
    if (listing)
    {
        if (split || arg != argc) fail("--symbols writes to stdout");
        list_symbols();
    }
    else if (split)
    {
        if (argc - arg != 2) fail("--split needs code and data paths");
        convert(argv[arg], argv[arg + 1]);
    }
    else
    {
        if (argc - arg > 1) fail("unexpected argument");
        convert(argv[arg], NULL);
    }
    return 0;
}
