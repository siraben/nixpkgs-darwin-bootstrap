/* The bootstrap compiler does not link libm. Gawk's builtins need these
 * additional functions even when an input program uses only integers. */
#include <errno.h>
#include <math.h>

/* At 2^52 every finite binary64 value is already an integer. */
double modf(double x, double *whole)
{
    if (fabs(x) >= 4503599627370496.0)
    {
        *whole = x;
        return x < 0 ? -0.0 : 0.0;
    }
    *whole = (long)x;
    return x - *whole;
}

double floor(double x)
{
    double whole;
    return modf(x, &whole) < 0 ? whole - 1 : whole;
}

double ceil(double x)
{
    double whole;
    return modf(x, &whole) > 0 ? whole + 1 : whole;
}

/* Use the processor's elementary functions. Each sequence leaves the
 * x87 stack as it found it. fpatan takes y below x on the stack. */
double sqrt(double x)
{
    __asm__("fldl %1; fsqrt; fstpl %0" : "=m"(x) : "m"(x));
    return x;
}

double atan2(double y, double x)
{
    __asm__("fldl %1; fldl %2; fpatan; fstpl %0" : "=m"(y) : "m"(y), "m"(x));
    return y;
}

double sin(double x)
{
    __asm__("fldl %1; fsin; fstpl %0" : "=m"(x) : "m"(x));
    return x;
}

double cos(double x)
{
    __asm__("fldl %1; fcos; fstpl %0" : "=m"(x) : "m"(x));
    return x;
}

/* Keep integer powers exact while the products fit. For a fractional
 * exponent, use the same log and exp functions as GCC's generators. */
double pow(double base, double exponent)
{
    double whole, result = 1;
    if (modf(exponent, &whole) == 0 && fabs(exponent) <= 2147483647)
    {
        unsigned int power = fabs(exponent);
        if (exponent < 0) base = 1 / base;
        while (power)
        {
            if (power & 1) result *= base;
            base *= base;
            power >>= 1;
        }
        return result;
    }
    if (base > 0) return exp(exponent * log(base));
    if (base == 0 && exponent > 0) return 0;
    errno = EDOM;
    return sqrt(-1);
}
