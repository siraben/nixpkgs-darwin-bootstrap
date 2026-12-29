#include <gmp.h>

int main(void)
{
    mpz_t a;
    mpz_init_set_ui(a, 6);
    mpz_mul_ui(a, a, 7);
    int ok = mpz_cmp_ui(a, 42) == 0;
    mpz_clear(a);
    return !ok;
}
