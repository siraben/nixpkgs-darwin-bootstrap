/* Emit a zero-extended hex2 pointer for each distinct C++ initializer
 * in link order. Darwin crt1 walks this table before calling main. */
#include "boot-stream.h"
static int label_char(int c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
           c == '_' || c == '.' || c == '$';
}

static char **seen;
static int nseen, capseen;

static int already_seen(const char *s)
{
    int i;
    for (i = 0; i < nseen; i++)
        if (strcmp(seen[i], s) == 0) return 1;
    if (nseen == capseen)
    {
        capseen = capseen ? capseen * 2 : 64;
        seen = realloc(seen, capseen * sizeof(char *));
        if (!seen)
        {
            fprintf(stderr, "ctor-table: out of memory\n");
            exit(1);
        }
    }
    seen[nseen] = strdup(s);
    nseen++;
    return 0;
}

int main(int argc, char **argv)
{
    int a;
    char buf[16384];
    for (a = 1; a < argc; a++)
    {
        FILE *f = fopen(argv[a], "rb");
        int c;
        if (!f) stream_fail("ctor-table: cannot open input");
        stream_reset();
        c = stream_get(f);
        while (c != EOF)
        {
            int n = 0, is_label = (c == ':'), saw_marker;
            if (is_label)
            {
                /* collect the maximal label-char run after ':' */
                while ((c = stream_get(f)) != EOF && c != '\n' && label_char(c))
                    if (n < (int)sizeof(buf) - 1)
                        buf[n++] = (char)c;
                    else
                        stream_fail("ctor-table: label too long");
            }
            /* consume the rest of the line */
            while (c != EOF && c != '\n')
                c = stream_get(f);
            if (is_label && n > 0)
            {
                buf[n] = '\0';
                saw_marker = strstr(buf, "_GLOBAL__sub_I") != NULL;
                if (saw_marker && !already_seen(buf))
                {
                    stream_put('&');
                    stream_string(buf);
                    stream_string("\n!0x00 !0x00 !0x00 !0x00\n");
                }
            }
            if (c == EOF) break;
            c = stream_get(f); /* step past '\n' to next line */
        }
        fclose(f);
    }
    stream_flush();
    return 0;
}
