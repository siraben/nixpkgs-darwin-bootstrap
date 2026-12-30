/* An input section keeps its original address. Its output section and
 * offset determine its final address once we have selected the archive
 * members and know how much space the stubs and common symbols need. */
#ifndef BOOT_LD_H
#define BOOT_LD_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "macho.h"

#define BASE 0x100000000ULL
#define LIMIT 0x40000000

typedef struct object Object;
typedef struct input Input;
typedef struct output Output;
typedef struct symbol Symbol;

struct object
{
    Object *next;
    const char *path;
    Input *sections;
    unsigned nsections;
    const struct nlist *names;
    unsigned count;
    const char *strings;
    Symbol **symbols;
    int selected;
};

struct input
{
    const struct section *header;
    const char *bytes;
    const struct relocation *relocs;
    Output *output;
    unsigned offset;
};

struct output
{
    struct section header;
    unsigned index;
    Output *next;
};

enum definition
{
    MISSING,
    COMMON,
    DEFINED,
    ABSOLUTE,
    IMPORT
};
struct symbol
{
    const char *name;
    Symbol *next, *chain, *next_cell;
    enum definition kind;
    Input *section;
    Object *owner;
    uint64_t value;
    unsigned align;
    int weak, required;
    unsigned got, stub;
};

typedef struct
{
    char *data;
    unsigned size, capacity;
} Buffer;

extern const char *program_name;
extern Object *objects;
extern Symbol *globals;
extern Output *sections;
extern unsigned header_end, text_end, data_end, vm_end;
extern Output *pointers, *stubs;
extern Symbol *cells;
extern Buffer rebase, bind;
extern const char *output_path, *map_path, *sdk;
extern unsigned deployment;
extern int system_library;

void fail(const char *detail, const char *path);
void *allocate(size_t count, size_t size);
char *join(const char *a, const char *b, const char *c);
char *read_file(const char *path, unsigned *length);
unsigned align_to(unsigned n, unsigned power);
unsigned append(Buffer *b, const void *p, unsigned size);
void byte(Buffer *b, unsigned value);
void string(Buffer *b, const char *s);
void add_file(const char *path);
Symbol *lookup(const char *name, int create);
void resolve(void);
void import_system(const char *path);
uint64_t address(Symbol *sym);
Symbol *target(Object *obj, unsigned info);
void layout(void);
void relocate(char *image);
void emit(void);

#endif
