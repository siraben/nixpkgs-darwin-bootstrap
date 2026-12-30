/* The pinned SDK ships TAPI v4 text stubs. Read the flow lists used by
 * these files. Only the first library and its named reexports can supply
 * symbols, and only for our target. */
#include "ld.h"

struct document
{
    char *name;
    struct document *next;
};

static int contains(struct document *list, const char *name)
{
    for (; list; list = list->next)
        if (!strcmp(list->name, name)) return 1;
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

/* Join a list split across lines. Return the first word to strtok. */
static char *items(char *v, char **next, const char *path)
{
    if (*v != '[') fail("expected TAPI list", path);
    char *end = strchr(v, ']');
    if (!end)
    {
        end = strchr(*next, ']');
        if (!end) fail("unterminated TAPI list", path);
        (*next)[-1] = ' ';
        *next = end + 1;
    }
    *end = 0;
    return strtok(v + 1, ", \n");
}

static int has_target(char *v, char **next, const char *path)
{
    for (char *s = items(v, next, path); s; s = strtok(NULL, ", \n"))
        if (!strcmp(unquote(s), "x86_64-macos")) return 1;
    return 0;
}

void import_tbd(const char *path)
{
    unsigned size;
    char *data = read_file(path, &size);
    Library *root = NULL;
    struct document *reexports = NULL;
    int enabled = 0, primary = 0, mac = 0, exports = 0, dependencies = 0;
    for (char *p = data; *p;)
    {
        char *line = p;
        p += strcspn(p, "\n");
        if (*p) *p++ = 0;
        int top = *line != ' ';
        char *key = line + strspn(line, " -");
        char *v = strchr(key, ':');
        if (!v) continue;
        *v++ = 0;
        v += strspn(v, " ");
        if (top)
        {
            exports = !strcmp(key, "exports") || !strcmp(key, "reexports");
            dependencies = !strcmp(key, "reexported-libraries");
            if (!strcmp(key, "tbd-version") && strcmp(v, "4"))
                fail("expected TAPI v4", path);
            if (!strcmp(key, "targets"))
                mac = has_target(v, &p, path);
            else if (!strcmp(key, "install-name"))
            {
                primary = !root;
                if (primary)
                {
                    if (!mac) fail("stub has no x86_64 macOS target", path);
                    root = load_library(unquote(v));
                }
                enabled = primary || (mac && contains(reexports, unquote(v)));
            }
            else if (primary && !strcmp(key, "current-version"))
                root->current = version(v);
            else if (primary && !strcmp(key, "compatibility-version"))
                root->compatibility = version(v);
            if (exports || dependencies) mac = 0;
            continue;
        }
        if (!enabled || !(exports || dependencies)) continue;
        if (!strcmp(key, "targets"))
        {
            mac = has_target(v, &p, path);
            continue;
        }
        if (!mac) continue;
        int names = dependencies && !strcmp(key, "libraries");
        if (!names &&
            !(exports && (!strcmp(key, "symbols") || !strcmp(key, "weak-symbols"))))
            continue;
        for (char *s = items(v, &p, path); s; s = strtok(NULL, ", \n"))
        {
            char *name = unquote(s);
            if (names)
            {
                struct document *doc = allocate(1, sizeof(*doc));
                doc->name = name;
                doc->next = reexports;
                reexports = doc;
            }
            else
            {
                Symbol *sym = lookup(name, 0);
                if (sym && sym->kind == MISSING)
                {
                    sym->kind = IMPORT;
                    sym->ordinal = root->ordinal;
                }
            }
        }
    }
    if (!root) fail("missing TAPI install name", path);
    free(data);
}
