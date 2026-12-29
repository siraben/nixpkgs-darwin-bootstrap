/* Publish a compiler only after two successive builds agree. Nix
 * discards partial outputs on error. Reject two empty files as well. */
int main(int argc, char **argv)
{
    if (argc != 4) return 1;
    FILE *first = fopen(argv[1], "r");
    FILE *second = fopen(argv[2], "r");
    if (NULL == first) return 1;
    if (NULL == second) return 1;
    FILE *out = open(argv[3], 1537, 448);
    if (NULL == out) return 1;
    int byte = fgetc(first);
    if (EOF == byte) return 1;
    while (EOF != byte)
    {
        if (byte != fgetc(second)) return 1;
        fputc(byte, out);
        byte = fgetc(first);
    }
    if (EOF != fgetc(second)) return 1;
    fclose(first);
    fclose(second);
    fclose(out);
    return 0;
}
