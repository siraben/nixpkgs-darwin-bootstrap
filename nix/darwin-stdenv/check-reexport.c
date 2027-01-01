/* libiconv re-exports locale_charset from libcharset. RTLD_FIRST
 * keeps an ordinary dependency from satisfying this lookup. */
#include <dlfcn.h>
#include <stdio.h>

int main(void)
{
    void *library = dlopen("./stripped.dylib", RTLD_NOW | RTLD_FIRST);
    if (!library)
    {
        fprintf(stderr, "%s\n", dlerror());
        return 1;
    }

    const char *(*charset)(void) = dlsym(library, "locale_charset");
    if (!charset)
    {
        fprintf(stderr, "%s\n", dlerror());
        return 1;
    }
    const char *name = charset();
    return !name || !*name;
}
