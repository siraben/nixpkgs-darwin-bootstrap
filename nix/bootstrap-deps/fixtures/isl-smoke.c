#include <isl/ctx.h>
#include <isl/val.h>

int main(void)
{
    isl_ctx *ctx = isl_ctx_alloc();
    isl_val *value = isl_val_int_from_si(ctx, 21);
    value = isl_val_mul_ui(value, 2);
    int ok = isl_val_get_num_si(value) == 42;
    isl_val_free(value);
    isl_ctx_free(ctx);
    return !ok;
}
