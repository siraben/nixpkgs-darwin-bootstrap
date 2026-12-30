/* Coreutils 5.0 predates mktemp. The compiler driver needs a private
 * directory, while Nixpkgs passes templates for ordinary files. */
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int usage(void)
{
    fputs("usage: mktemp [-d] [-p DIR | -t] [TEMPLATE ending in XXXXXX]\n", stderr);
    return 2;
}

int main(int argc, char **argv)
{
    int directory = 0;
    const char *prefix = NULL;
    int i = 1;
    while (i < argc && argv[i][0] == '-')
    {
        const char *arg = argv[i++];
        if (!strcmp(arg, "--")) break;
        if (!strcmp(arg, "-d") || !strcmp(arg, "--directory"))
            directory = 1;
        else if (!strcmp(arg, "-p") && i < argc)
            prefix = argv[i++];
        else if (!strcmp(arg, "-t") || !strcmp(arg, "--tmpdir"))
            prefix = "";
        else if (!strncmp(arg, "--tmpdir=", 9))
            prefix = arg + 9;
        else
            return usage();
    }
    if (argc - i > 1) return usage();
    const char *pattern = i < argc ? argv[i] : "tmp.XXXXXX";
    if (i == argc && !prefix) prefix = "";
    if (prefix && !*prefix)
    {
        prefix = getenv("TMPDIR");
        if (!prefix || !*prefix) prefix = "/tmp";
    }
    if (prefix && pattern[0] == '/') return usage();
    char name[PATH_MAX];
    int n = snprintf(name, sizeof(name), "%s%s%s", prefix ? prefix : "",
                     prefix ? "/" : "", pattern);
    if (n < 6 || n >= sizeof(name) || strcmp(name + n - 6, "XXXXXX")) return usage();

    if (directory)
    {
        if (!mkdtemp(name)) goto fail;
    }
    else
    {
        int fd = mkstemp(name);
        if (fd < 0 || close(fd) < 0) goto fail;
    }
    return puts(name) == EOF;

fail:
    perror("mktemp");
    return 1;
}
