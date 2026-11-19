/* Radix padding, including GCC genopinit's exact %#08x formatting case. */
#include <stdio.h>

static int emit(const char *format, ...)
{
    va_list args;
    int result;
    va_start(args, format);
    result = vfprintf(stdout, format, args);
    va_end(args);
    return result;
}

int main(void)
{
    char buffer[128];
    printf("%02x %02x %04x %04X %04o %#o %#X\n",
           0, 12, 12, 12, 12, 12, 12);
    fprintf(stdout, "%#08x %#08X %#08x %#08X\n",
            0x10f10, 0x10f10, 0, 0);
    emit("%#08x %#08X %#08x %#08X\n", 12, 12, 0x12b2c, 0x12b2c);
    snprintf(buffer, sizeof(buffer), "%#8x|%-#8x|%#08o|%08d|%-08d|",
             12, 12, 12, -12, -12);
    puts(buffer);
    return 0;
}
