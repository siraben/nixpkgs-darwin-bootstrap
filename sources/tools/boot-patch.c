/* Apply unified diffs before TinyCC or GNU patch is available.
 *
 *   boot-patch [-pN] [-d DIR] [-s] [-R] [PATCHFILE]
 *
 * Each hunk describes two sequences of lines. Match the old sequence
 * against the input, then emit the new sequence in its place. A second
 * pass should find the replacement at the same position. We require
 * all context lines and only modify existing text files. With -R,
 * undo the hunks in the same files to recover the upstream source.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct lines
{
    char **items;
    int count;
    int limit;
    int newline;
};

struct change
{
    int start;
    int consumed;
    struct lines *before;
    struct lines *after;
};

void fail(char *message, char *detail)
{
    fputs("boot-patch: ", stderr);
    fputs(message, stderr);
    if (detail) fputs(detail, stderr);
    fputc('\n', stderr);
    exit(1);
}

void *allocate(int size)
{
    void *memory = malloc(size);
    if (!memory) fail("out of memory", NULL);
    return memory;
}

struct lines *new_lines(int limit)
{
    struct lines *text = allocate(sizeof(struct lines));
    text->items = allocate((limit + 1) * sizeof(char *));
    text->count = 0;
    text->limit = limit;
    text->newline = 1;
    return text;
}

void append(struct lines *text, char *line)
{
    if (text->count >= text->limit) fail("too many lines in hunk", NULL);
    text->items[text->count] = line;
    text->count++;
}

/* Split in place. A line can then be shared between the original,
 * the two sides of a hunk and the result without copying its bytes. */
struct lines *read_lines(FILE *input)
{
    int capacity = 65536;
    char *buffer = allocate(capacity);
    int size = 0;
    int count = 0;
    int c;
    while ((c = fgetc(input)) != EOF)
    {
        if (!c) fail("binary input", NULL);
        if (size + 1 == capacity)
        {
            capacity *= 2;
            buffer = realloc(buffer, capacity);
            if (!buffer) fail("out of memory", NULL);
        }
        buffer[size++] = c;
        if (c == '\n') count++;
    }
    buffer[size] = 0;
    struct lines *text = new_lines(count + 1);
    if (size) text->newline = buffer[size - 1] == '\n';

    int start = 0;
    int i;
    for (i = 0; i < size; i++)
    {
        if (buffer[i] != '\n') continue;
        buffer[i] = 0;
        append(text, buffer + start);
        start = i + 1;
    }
    if (start < size) append(text, buffer + start);
    return text;
}

struct lines *read_input(char *path)
{
    if (!path) return read_lines(stdin);
    FILE *input = fopen(path, "r");
    if (!input) fail("cannot read ", path);
    struct lines *text = read_lines(input);
    fclose(input);
    return text;
}

void write_lines(char *path, struct lines *text)
{
    FILE *output = fopen(path, "w");
    if (!output) fail("cannot write ", path);
    int i;
    for (i = 0; i < text->count; i++)
    {
        fputs(text->items[i], output);
        if (i + 1 < text->count || text->newline) fputc('\n', output);
    }
    if (fclose(output)) fail("cannot close ", path);
}

int starts_with(char *s, char *prefix)
{
    return strncmp(s, prefix, strlen(prefix)) == 0;
}

/* A unified diff may call the old file foo.orig and the new one foo.
 * Use the destination name. Timestamps follow a tab in the header. */
char *file_name(char *name, int strip, char *directory)
{
    char *stamp = strchr(name, '\t');
    if (stamp) *stamp = 0;
    if (*name == '/') fail("absolute target: ", name);
    while (strip > 0)
    {
        char *slash = strchr(name, '/');
        if (!slash) fail("cannot strip path components from ", name);
        name = slash + 1;
        strip--;
    }
    if (!*name || *name == '/') fail("invalid target: ", name);
    char *part = name;
    while (part)
    {
        if (starts_with(part, "../") || !strcmp(part, ".."))
            fail("invalid target: ", name);
        part = strchr(part, '/');
        if (part) part++;
    }
    if (!directory) return name;
    char *path = allocate(strlen(directory) + strlen(name) + 2);
    strcpy(path, directory);
    strcat(path, "/");
    strcat(path, name);
    return path;
}

char *decimal(char *s, int *value)
{
    if (*s < '0' || *s > '9') fail("expected a number: ", s);
    int n = 0;
    while (*s >= '0' && *s <= '9')
    {
        if (n > 100000000) fail("number too large", NULL);
        n = 10 * n + (*s - '0');
        s++;
    }
    *value = n;
    return s;
}

/* A range with no comma describes a single line. An empty range
 * starts just after the named line, including line zero. */
char *range(char *s, int *start, int *count)
{
    s = decimal(s, start);
    *count = 1;
    if (*s == ',') s = decimal(s + 1, count);
    if (*count) (*start)--;
    return s;
}

int read_change(struct lines *patch, int index, struct change *change, int reverse)
{
    char *header = patch->items[index++];
    int start;
    int old_count;
    int new_count;
    int new_start;
    char *s = range(header + 4, &start, &old_count);
    if (!starts_with(s, " +")) fail("bad hunk header: ", header);
    s = range(s + 2, &new_start, &new_count);
    if (!starts_with(s, " @@")) fail("bad hunk header: ", header);
    if (start < 0 || new_start < 0) fail("invalid range: ", header);
    if (!old_count && !new_count) fail("empty hunk: ", header);
    if (old_count > patch->count || new_count > patch->count)
        fail("truncated hunk", NULL);

    struct lines *before = new_lines(old_count);
    struct lines *after = new_lines(new_count);
    while (before->count < old_count || after->count < new_count)
    {
        if (index >= patch->count) fail("truncated hunk", NULL);
        char *line = patch->items[index++];
        if (*line == '-')
            append(before, line + 1);
        else if (*line == '+')
            append(after, line + 1);
        else if (*line == ' ' || !*line)
        {
            /* Some editors trim the single space on a blank context line. */
            char *body = *line ? line + 1 : line;
            append(before, body);
            append(after, body);
        }
        else
            fail("unexpected hunk line: ", line);
    }
    if (reverse)
    {
        change->start = new_start;
        change->before = after;
        change->after = before;
    }
    else
    {
        change->start = start;
        change->before = before;
        change->after = after;
    }
    return index;
}

int matches(struct lines *file, int at, struct lines *pattern)
{
    if (at < 0 || at + pattern->count > file->count) return 0;
    int i;
    for (i = 0; i < pattern->count; i++)
        if (strcmp(file->items[at + i], pattern->items[i])) return 0;
    return 1;
}

/* When one side is a prefix of the other, the longer match decides
 * whether an addition or deletion has already happened. */
int match_change(struct lines *file, int at, struct change *change)
{
    struct lines *before = change->before;
    struct lines *after = change->after;
    int count = -1;
    if (matches(file, at, before)) count = before->count;
    if (after->count > count)
        if (matches(file, at, after)) count = after->count;
    change->consumed = count;
    return count >= 0;
}

/* Search outwards from the line given in the diff. A replacement
 * found here wins over a more distant copy of the original text.
 * Never consume an input line twice, even in repetitive files. */
int locate(struct lines *file, int cursor, struct change *change)
{
    int hint = change->start;
    if (hint < cursor) hint = cursor;
    if (hint > file->count) hint = file->count;
    int distance;
    for (distance = 0; distance <= file->count - cursor; distance++)
    {
        if (match_change(file, hint + distance, change)) return hint + distance;
        if (distance == 0 || hint - distance < cursor) continue;
        if (match_change(file, hint - distance, change)) return hint - distance;
    }
    return -1;
}

int apply_file(struct lines *patch, int index, char *path, int reverse)
{
    struct lines *file = read_input(path);
    struct lines *result = new_lines(file->count + patch->count);
    result->newline = file->newline;
    struct change *change = allocate(sizeof(struct change));
    int cursor = 0;
    int first = index;
    while (index < patch->count)
    {
        char *header = patch->items[index];
        if (starts_with(header, "\\ ")) fail("unsupported marker: ", header);
        if (!starts_with(header, "@@ -")) break;
        index = read_change(patch, index, change, reverse);
        int at = locate(file, cursor, change);
        if (at < 0)
        {
            fputs(header, stderr);
            fputc('\n', stderr);
            fail("hunk does not apply to ", path);
        }
        while (cursor < at)
            append(result, file->items[cursor++]);
        cursor += change->consumed;
        struct lines *after = change->after;
        int i;
        for (i = 0; i < after->count; i++)
            append(result, after->items[i]);
    }
    if (index == first) fail("no hunks for ", path);
    while (cursor < file->count)
        append(result, file->items[cursor++]);
    write_lines(path, result);
    return index;
}

int main(int argc, char **argv)
{
    char *directory = NULL;
    char *input = NULL;
    int strip = 0;
    int silent = 0;
    int reverse = 0;
    int i;
    for (i = 1; i < argc; i++)
    {
        char *arg = argv[i];
        if (!strcmp(arg, "-d"))
        {
            if (++i == argc) fail("-d needs a directory", NULL);
            directory = argv[i];
        }
        else if (!strcmp(arg, "-s"))
            silent = 1;
        else if (!strcmp(arg, "-R"))
            reverse = 1;
        else if (starts_with(arg, "-p"))
        {
            char *end = decimal(arg + 2, &strip);
            if (*end) fail("bad option: ", arg);
        }
        else if (*arg == '-')
            fail("unknown option: ", arg);
        else if (input)
            fail("more than one patch file", NULL);
        else
            input = arg;
    }

    struct lines *patch = read_input(input);
    int files = 0;
    i = 0;
    while (i < patch->count)
    {
        char *old = patch->items[i++];
        if (!starts_with(old, "--- ")) continue;
        if (i == patch->count) fail("missing +++ header", NULL);
        char *new = patch->items[i++];
        if (!starts_with(new, "+++ ")) fail("missing +++ header", NULL);
        if (starts_with(old, "--- /dev/null"))
            fail("file creation is unsupported", NULL);
        char *path = file_name(new + 4, strip, directory);
        if (!silent)
        {
            fputs("patching file ", stdout);
            fputs(path, stdout);
            fputc('\n', stdout);
        }
        i = apply_file(patch, i, path, reverse);
        files++;
    }
    if (!files) fail("no unified diff found", NULL);
    return 0;
}
