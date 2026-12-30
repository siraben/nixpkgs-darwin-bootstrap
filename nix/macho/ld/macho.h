/* The on-disk structures used here are little endian, like the Intel seed.
 * An archive member can start at an odd multiple of two bytes. */
#ifndef BOOT_MACHO_H
#define BOOT_MACHO_H
#include <stdint.h>

#define MH_MAGIC_64 0xfeedfacf
#define CPU_X86_64 0x01000007
#define MH_OBJECT 1
#define MH_EXECUTE 2
#define MH_DYLIB 6
#define MH_NO_REEXPORTED_DYLIBS 0x100000
#define MH_NOUNDEFS 1
#define MH_DYLDLINK 4
#define MH_TWOLEVEL 0x80
#define MH_PIE 0x200000

#define LC_SEGMENT_64 0x19
#define LC_SYMTAB 2
#define LC_DYSYMTAB 0xb
#define LC_LOAD_DYLIB 0xc
#define LC_ID_DYLIB 0xd
#define LC_RPATH 0x8000001c
#define LC_LOAD_DYLINKER 0xe
#define LC_UUID 0x1b
#define LC_CODE_SIGNATURE 0x1d
#define LC_DYLD_INFO_ONLY 0x80000022
#define LC_VERSION_MIN_MACOSX 0x24
#define LC_MAIN 0x80000028
#define LC_BUILD_VERSION 0x32
#define PLATFORM_MACOS 1

#define S_ZEROFILL 1
#define S_LITERAL_POINTERS 5
#define S_MOD_INIT_FUNC_POINTERS 9
#define S_MOD_TERM_FUNC_POINTERS 10
#define S_COALESCED 11
#define S_16BYTE_LITERALS 14
#define S_ATTR_DEBUG 0x02000000
#define S_ATTR_PURE_INSTRUCTIONS 0x80000000
#define S_ATTR_SOME_INSTRUCTIONS 0x400

#define N_STAB 0xe0
#define N_TYPE 0x0e
#define N_EXT 1
#define N_PEXT 0x10
#define N_UNDF 0
#define N_ABS 2
#define N_SECT 0x0e
#define N_WEAK_REF 0x40
#define N_WEAK_DEF 0x80

enum relocation_kind
{
    UNSIGNED,
    SIGNED,
    BRANCH,
    GOT_LOAD,
    GOT,
    SUBTRACTOR,
    SIGNED_1,
    SIGNED_2,
    SIGNED_4
};

#pragma pack(push, 1)
struct header
{
    uint32_t magic, cpu, subtype, type, count, size, flags, reserved;
};
struct command
{
    uint32_t kind, size;
};
struct segment
{
    struct command cmd;
    char name[16];
    uint64_t address, vmsize, offset, filesize;
    uint32_t maxprot, prot, count, flags;
};
struct section
{
    char name[16], segment[16];
    uint64_t address, size;
    uint32_t offset, align, relocations, count, flags, reserved[3];
};
struct dylib_command
{
    struct command cmd;
    uint32_t name, timestamp, current, compatibility;
};
struct symtab
{
    struct command cmd;
    uint32_t symbols, count, strings, size;
};
struct nlist
{
    uint32_t name;
    uint8_t type, section;
    uint16_t desc;
    uint64_t value;
};
struct relocation
{
    uint32_t offset, info;
};
#pragma pack(pop)
#endif
