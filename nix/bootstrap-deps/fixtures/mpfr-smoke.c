#include <mpfr.h>

int main(void)
{
    mpfr_t x;
    mpfr_init2(x, 53);
    mpfr_set_d(x, 10.5, MPFR_RNDN);
    mpfr_mul_ui(x, x, 4, MPFR_RNDN);
    int ok = mpfr_cmp_ui(x, 42) == 0;
    mpfr_clear(x);
    return !ok;
}
