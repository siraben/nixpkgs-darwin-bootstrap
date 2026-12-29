/* The code follows the Mach-O header. Start writable data at the next
 * 64 KiB boundary so the two segments never share a page. */
#define BASE 0x600000UL
#define HEADER 1024
#define ALIGN 0x10000UL
