/* The pinned SDK describes libSystem and its reexports in one TAPI v4
 * stub. Read its flow lists only. A symbol for a different platform, or
 * a name mentioned in an unrelated document, is not a macOS import. */
#include "ld.h"

struct library
{
    char *name;
    struct library *next;
};

static int contains(struct library *libs, const char *name)
{
    for (; libs; libs = libs->next)
        if (!strcmp(libs->name, name)) return 1;
    return 0;
}

static char *unquote(char *s)
{
    size_t n = strlen(s);
    if (n > 1 && (*s == '\'' || *s == '"') && s[n - 1] == *s)
    {
        s[n - 1] = 0;
        return s + 1;
    }
    return s;
}

void import_system(const char *path)
{
    unsigned size;
    char *data = read_file(path, &size);
    struct library root = {"/usr/lib/libSystem.B.dylib", NULL};
    struct library *libs = &root;
    int enabled = 0, mac = 0, exports = 0, reexports = 0;
    for (char *p = data; *p;)
    {
        char *line = p;
        p += strcspn(p, "\n");
        if (*p) *p++ = 0;
        int top = *line != ' ';
        line += strspn(line, " -");
        char *key = line;
        char *v = strchr(line, ':');
        if (!v) continue;
        *v++ = 0;
        v += strspn(v, " ");
        if (top)
        {
            exports = !strcmp(key, "exports") || !strcmp(key, "reexports");
            reexports = !strcmp(key, "reexported-libraries");
            if (!strcmp(key, "install-name")) enabled = contains(libs, unquote(v));
            mac = 0;
            continue;
        }
        if (!enabled || !(exports || reexports) || *v != '[') continue;
        int targets = !strcmp(key, "targets");
        int libraries = reexports && !strcmp(key, "libraries");
        int symbols =
            exports && (!strcmp(key, "symbols") || !strcmp(key, "weak-symbols"));
        if (targets) mac = 0;
        if (!targets && !libraries && !symbols) continue;
        /* Extend the first line up to the closing bracket, if necessary. */
        char *end = strchr(v, ']');
        if (!end)
        {
            end = strchr(p, ']');
            if (!end) fail("unterminated TAPI list", path);
            p[-1] = ' ';
            p = end + 1;
        }
        *end = 0;
        for (char *s = strtok(v + 1, ", \n"); s; s = strtok(NULL, ", \n"))
        {
            char *name = unquote(s);
            if (targets)
            {
                if (!strcmp(name, "x86_64-macos")) mac = 1;
            }
            else if (mac && libraries)
            {
                struct library *lib = allocate(1, sizeof(*lib));
                lib->name = name;
                lib->next = libs;
                libs = lib;
            }
            else if (mac && symbols)
            {
                Symbol *sym = lookup(name, 0);
                if (sym && sym->kind == MISSING)
                {
                    sym->kind = IMPORT;
                    sym->ordinal = 1;
                }
            }
        }
    }
    free(data);
}
