/* cctools supplies the CPU types and subtypes. Only the protection
 * bits from <mach/vm_prot.h> enter the x86_64 object header. */
#include <mach/machine-cctools.h>
#define VM_PROT_READ 1
#define VM_PROT_WRITE 2
#define VM_PROT_EXECUTE 4
