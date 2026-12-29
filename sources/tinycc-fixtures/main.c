unsigned long strlen(const char *s);

/* The pointer and its target both move from the flat file to __DATA. */
static char message[] = "bootstrap";
static char *text = message;

int main(void)
{
    if (text != message)
        return 1;
    return (int)strlen(text);
}
