/* Nixpkgs writes linker arguments with Bash printf %q. The compiler
 * can also supply quoted words or a nested response file. Unquote
 * each file in place so the option and input passes see the same argv. */
#include <ctype.h>
#include <unistd.h>
#include "ld.h"

static void expand(Buffer *args, char *arg, unsigned depth)
{
    /* Darwin install names such as @rpath/libfoo.dylib are literal. */
    if (arg[0] != '@' || !arg[1] || !strncmp(arg, "@rpath/", 7) ||
        !strncmp(arg, "@loader_path/", 13) || !strncmp(arg, "@executable_path/", 17) ||
        access(arg + 1, R_OK))
    {
        append(args, &arg, sizeof(arg));
        return;
    }
    if (depth >= 32) fail("response files nested too deeply", arg);
    unsigned size;
    char *p = read_file(arg + 1, &size);
    if (memchr(p, 0, size)) fail("NUL in response file", arg);
    while (*p)
    {
        while (isspace((unsigned char)*p))
            ++p;
        if (!*p) break;
        char *word = p, *out = p;
        int quote = 0;
        while (*p && (quote || !isspace((unsigned char)*p)))
        {
            int c = *p++;
            if (c == '\\')
            {
                if (!*p) fail("trailing backslash in response file", arg);
                *out++ = *p++;
            }
            else if (c == quote)
                quote = 0;
            else if (!quote && (c == '\'' || c == '"'))
                quote = c;
            else
                *out++ = c;
        }
        if (quote) fail("unterminated quote in response file", arg);
        if (*p) ++p;
        *out = 0;
        expand(args, word, depth + 1);
    }
}

void expand_arguments(int *argc, char ***argv)
{
    Buffer args = {0};
    append(&args, *argv, sizeof(char *));
    for (int i = 1; i < *argc; i++)
        expand(&args, (*argv)[i], 0);
    *argc = args.size / sizeof(char *);
    append(&args, NULL, sizeof(char *));
    *argv = (char **)args.data;
}
