int puts(const char *s);

int main(void)
{
    /* The conditional expression and the enclosing if need distinct jumps. */
    if (1 ? 1 : 0)
        puts("libc-mini");
    return 0;
}
