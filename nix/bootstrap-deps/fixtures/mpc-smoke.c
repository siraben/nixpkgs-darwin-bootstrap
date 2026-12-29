#include <mpc.h>

int main(void)
{
    mpc_t z;
    mpc_init2(z, 53);
    mpc_set_ui_ui(z, 1, 2, MPC_RNDNN);
    mpc_sqr(z, z, MPC_RNDNN);
    int ok = mpc_cmp_si_si(z, -3, 4) == 0;
    mpc_clear(z);
    return !ok;
}
