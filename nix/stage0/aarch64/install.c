/* Install one executable in an empty Nix output. No shell, coreutils
 * or symlinks back to the compiler in the installed file. */
int make_directory(char *path)
{
    asm("'20825ff8'"   /* ldr x0, [x17, #-8] */
        "'a13d80d2'"   /* mov x1, #0755 */
        "'101180d2'"   /* mov x16, #136 (mkdir) */
        "'011000d4'"   /* svc #0x80 */
        "'e0379f9a'"); /* cset x0, cs */
}

char *child(char *dir, char *name)
{
    int len = strlen(dir);
    char *path = malloc(len + strlen(name) + 2);
    int i = 0;
    while (i < len)
    {
        path[i] = dir[i];
        i = i + 1;
    }
    path[len] = '/';
    i = 0;
    while (name[i] != 0)
    {
        if ('/' == name[i]) exit(1);
        path[len + 1 + i] = name[i];
        i = i + 1;
    }
    path[len + 1 + i] = 0;
    return path;
}

int main(int argc, char **argv)
{
    if (argc != 4) return 1;
    FILE *input = fopen(argv[1], "r");
    if (NULL == input) return 1;
    if (make_directory(argv[3])) return 1;
    char *bin = child(argv[3], "bin");
    if (make_directory(bin)) return 1;
    char *path = child(bin, argv[2]);
    /* O_WRONLY | O_CREAT | O_EXCL, 0700 */
    FILE *output = open(path, 2561, 448);
    if (NULL == output) return 1;
    int byte = fgetc(input);
    if (EOF == byte) return 1;
    while (EOF != byte)
    {
        fputc(byte, output);
        byte = fgetc(input);
    }
    fclose(output);
    fclose(input);
    return 0;
}
