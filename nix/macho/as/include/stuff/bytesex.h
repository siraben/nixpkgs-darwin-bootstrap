/* The full libstuff header imports every CPU's kernel thread state.
 * The native assembler needs the object formats and byte order only. */
#ifndef _STUFF_BYTESEX_H_
#define _STUFF_BYTESEX_H_
#include <mach/machine.h>
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <mach-o/reloc.h>
#include <stuff/bool.h>

enum byte_sex
{
    UNKNOWN_BYTE_SEX,
    BIG_ENDIAN_BYTE_SEX,
    LITTLE_ENDIAN_BYTE_SEX
};

#endif
