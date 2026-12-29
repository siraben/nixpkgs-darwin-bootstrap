/* Hex2 needs all code before all data. MesCC and elf64-to-m1 mark
 * each object's boundary with :ELF_data followed by :HEX2_data.
 * Read objects in link order once for each section. Only buffer a
 * marker and one extra byte, even if a data line is many MiB long. */
#include <stdio.h>
#include <string.h>

#define CODE 0
#define DATA 1

int copy_section(FILE *input, int wanted)
{
    char prefix[12];
    int section = CODE;
    int c = fgetc(input);
    while (c != EOF)
    {
        int n = 0;
        while (n < 11 && c != EOF && c != '\n')
        {
            prefix[n++] = c;
            c = fgetc(input);
        }
        prefix[n] = 0;

        int emit = section == wanted;
        if (strcmp(prefix, ":ELF_data") == 0)
        {
            if (section == DATA) return 1;
            section = DATA;
            emit = 0;
        }
        if (strcmp(prefix, ":HEX2_data") == 0) emit = 0;
        /* Some MesCC outputs contain '<' alone on a progress line. */
        if (strcmp(prefix, "<") == 0) emit = 0;

        int i;
        if (emit)
        {
            for (i = 0; i < n; i++)
                fputc(prefix[i], stdout);
        }
        while (c != EOF && c != '\n')
        {
            if (emit) fputc(c, stdout);
            c = fgetc(input);
        }
        /* An unterminated record must not swallow the next object's label. */
        if (emit) fputc('\n', stdout);
        if (c != EOF) c = fgetc(input);
    }
    return section != DATA;
}

int merge(int argc, char **argv)
{
    int section;
    for (section = CODE; section <= DATA; section++)
    {
        if (section == DATA)
        {
            char *boundary = ":ELF_data\n:HEX2_data\n";
            while (*boundary)
                fputc(*boundary++, stdout);
        }
        int i;
        for (i = 2; i < argc; i++)
        {
            FILE *input = fopen(argv[i], "r");
            int status = 1;
            if (input != NULL)
            {
                status = copy_section(input, section);
                if (fclose(input)) status = 1;
            }
            if (status)
            {
                fputs("m1-split: cannot read one code/data boundary in ", stderr);
                fputs(argv[i], stderr);
                fputs("\n", stderr);
                return 1;
            }
        }
    }
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 2)
    {
        if (strcmp(argv[1], "--code") == 0) return copy_section(stdin, CODE);
        if (strcmp(argv[1], "--data") == 0) return copy_section(stdin, DATA);
    }
    if (argc > 2)
    {
        if (strcmp(argv[1], "--merge") == 0) return merge(argc, argv);
    }
    fputs("usage: m1-split --code | --data | --merge FILE ...\n", stderr);
    return 2;
}
