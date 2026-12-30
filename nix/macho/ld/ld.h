/* An input section keeps its original address. Its output section and
 * offset determine its final address once we have selected the archive
 * members and know how much space the stubs and common symbols need. */
#ifndef BOOT_LD_H
#define BOOT_LD_H
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "macho.h"

#define EXECUTABLE_BASE 0x100000000ULL
/* GCC reserves 1 GiB of virtual space for precompiled headers. Keep
 * zero-fill data within x86_64's relative addressing range, separate
 * from the 1 GiB limit on file-backed buffers. */
#define LIMIT 0x40000000U
#define VM_LIMIT 0x80000000U

typedef struct object Object;
typedef struct input Input;
typedef struct output Output;
typedef struct symbol Symbol;
typedef struct library Library;

/* Each ordinal in a bind record indexes the same ordered set of dylibs
 * as the LC_LOAD_DYLIB commands, whether named by an object or an SDK stub. */
struct library
{
    Library *next;
    const char *name;
    unsigned current, compatibility, ordinal;
};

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
    const struct dylib_command *library;
    const char *install_name;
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
    int weak, required, hidden;
    unsigned ordinal;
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
extern unsigned deployment, sdk_version, stack_size, header_padding;
extern int pad_install_names;
extern int dylib;
extern Library *libraries;
extern const char **interfaces;
extern unsigned ninterfaces;
extern uint64_t image_base;
extern const char *install_name;
extern unsigned current_version, compatibility_version;
extern const char **rpaths;
extern unsigned nrpaths;

void fail(const char *detail, const char *path);
void *allocate(size_t count, size_t size);
char *join(const char *a, const char *b, const char *c);
char *read_file(const char *path, unsigned *length);
unsigned align_to(unsigned n, unsigned power);
unsigned append(Buffer *b, const void *p, unsigned size);
void byte(Buffer *b, unsigned value);
void uleb(Buffer *b, uint64_t value);
void exports(Buffer *b);
unsigned command_space(void);
void string(Buffer *b, const char *s);
void expand_arguments(int *argc, char ***argv);
void add_file(const char *path);
void add_section(const char *segment, const char *name, const char *path);
Symbol *lookup(const char *name, int create);
void resolve(void);
unsigned version(const char *s);
Library *load_library(const char *name);
void import_tbd(const char *path);
uint64_t address(Symbol *sym);
Symbol *target(Object *obj, unsigned info);
void layout(void);
void relocate(char *image);
void emit(void);

#endif
