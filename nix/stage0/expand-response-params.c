/* Bootstrap implementation of the Nixpkgs wrapper interface.
 * Input arguments and recursively expanded @files go to stdout, each
 * terminated by NUL. Quoting is independent of shell expansion.
 * M2-Planet has no realloc. Reuse one token buffer at all depths.
 */
char *token;
enum
{
    limit = 16777216,
};

int space(int c)
{
    if (c == 32) return TRUE;
    if (c < 9) return FALSE;
    return c <= 13;
}

void expand(char *arg, int length, int depth)
{
    FILE *input = NULL;
    if (arg[0] == '@') input = fopen(arg + 1, "r");
    if (NULL == input)
    {
        write(stdout, arg, length + 1);
        return;
    }

    /* Reject recursive cycles before the stack or descriptor table
     * runs out. The build wrapper must never silently drop flags. */
    if (depth >= 128)
    {
        fputs("response file nesting too deep\n", stderr);
        exit(1);
    }
    int n = 0;
    int quoted = 0;
    int escaped = FALSE;
    int started = FALSE;
    int c = fgetc(input);
    while (EOF != c)
    {
        if ((0 == quoted) && (FALSE == escaped) && space(c))
        {
            if (started)
            {
                token[n] = 0;
                expand(token, n, depth + 1);
                n = 0;
                started = FALSE;
            }
        }
        else
        {
            started = TRUE;
            if ((FALSE == escaped) && (92 == c))
                escaped = TRUE;
            else if ((FALSE == escaped) && (quoted == c) && (0 != quoted))
                quoted = 0;
            else if ((FALSE == escaped) && (0 == quoted) && ((39 == c) || (34 == c)))
                quoted = c;
            else
            {
                escaped = FALSE;
                if (n >= limit)
                {
                    fputs("response file argument too long\n", stderr);
                    exit(1);
                }
                token[n] = c;
                n = n + 1;
            }
        }
        c = fgetc(input);
    }

    /* Nixpkgs also emits the last incomplete or empty argument. */
    if (started)
    {
        token[n] = 0;
        expand(token, n, depth + 1);
    }
    fclose(input);
}

int main(int argc, char **argv)
{
    token = malloc(limit + 1);
    int i = 1;
    while (i < argc)
    {
        expand(argv[i], strlen(argv[i]), 0);
        i = i + 1;
    }
    return 0;
}
