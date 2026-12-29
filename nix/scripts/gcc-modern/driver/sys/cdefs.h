/* GCC 10 accepts __has_cpp_attribute in C but rejects Clang's scoped
   attributes there. Let the SDK use its C fallback for that test. */
#ifndef __cplusplus
#undef __has_cpp_attribute
#endif
#include_next <sys/cdefs.h>
