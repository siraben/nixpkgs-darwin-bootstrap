/* Split M1 at :ELF_data, dropping both section markers. An explicit
 * --split-label also starts the data section and is itself data, even
 * if it is :ELF_data. Mes libc uses this for :__call_at_exit.
 *
 * --clean-mescc removes only lines consisting of a single '<'. Keep all
 * other bytes, including an unterminated last line, for later assembly.
 *
 * M2-Planet builds the first copy before Mes. TinyCC builds the next
 * copy for large links. Only buffer enough to recognize whole markers:
 * one data line in GCC's combined M1 can exceed 90 MiB. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int usage(void)
{
	fputs("usage: m1-split --clean-mescc | --code|--data [--split-label :name]\n", stderr);
	return 2;
}

int main(int argc, char **argv)
{
	int clean;
	int want_data;
	int data;
	int limit;
	char *label;
	char *buf;
	int c;
	int n;
	int emit;
	int i;

	if (argc != 2 && argc != 4) return usage();
	clean = strcmp(argv[1], "--clean-mescc") == 0;
	want_data = strcmp(argv[1], "--data") == 0;
	if (!clean && !want_data && strcmp(argv[1], "--code") != 0) return usage();

	limit = 11;
	label = NULL;
	if (argc == 4) {
		if (clean || strcmp(argv[2], "--split-label") != 0) return usage();
		label = argv[3];
		if (label[0] != ':') return usage();
		if (strlen(label) >= limit) limit = strlen(label) + 1;
	}
	buf = calloc(limit + 1, sizeof(char));
	if (buf == NULL) return 1;

	data = 0;
	c = fgetc(stdin);
	while (c != EOF) {
		n = 0;
		while (n < limit && c != EOF && c != '\n') {
			buf[n] = c;
			n = n + 1;
			c = fgetc(stdin);
		}
		buf[n] = 0;

		if (clean) {
			emit = strcmp(buf, "<") != 0;
		} else {
			emit = data == want_data;
			if (strcmp(buf, ":ELF_data") == 0) {
				data = 1;
				emit = 0;
			}
			if (strcmp(buf, ":HEX2_data") == 0) emit = 0;
			if (label != NULL) {
				if (strcmp(buf, label) == 0) {
					data = 1;
					emit = want_data;
				}
			}
		}
		if (emit) {
			i = 0;
			while (i < n) {
				fputc(buf[i], stdout);
				i = i + 1;
			}
		}
		while (c != EOF && c != '\n') {
			if (emit) fputc(c, stdout);
			c = fgetc(stdin);
		}
		/* Split output is concatenated with other objects, so every
		 * emitted record needs a terminating newline. */
		if (emit) {
			if (!clean || c == '\n') fputc('\n', stdout);
		}
		if (c != EOF) c = fgetc(stdin);
	}
	return 0;
}
