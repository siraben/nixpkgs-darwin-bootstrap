/* Padding must not depend on the compiler's operand-evaluation order. */
int printf(const char *, ...);

int main(void)
{
    printf("%02x %02x %04x %04X %04o %#o %#X\n",
           0, 12, 12, 12, 12, 12, 12);
    return 0;
}
