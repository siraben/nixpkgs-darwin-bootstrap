/* Use the same conversions with the first Clang and its successors. */
extern __bf16 __truncsfbf2(float);
extern float __extendbfsf2(__bf16);

extern unsigned short __truncsfhf2(float);
extern float __extendhfsf2(unsigned short);

int main(void)
{
    /* On Intel, Clang passes half values as integers to its helpers.
     * Let it generate the calls and keep both conversions observable. */
    volatile float input = 3.5f;
    volatile _Float16 half = input;
    if ((float)half != input) return 1;

    /* Apple silicon has hardware conversions. Also call the helpers
     * directly with the half-precision encodings of 3.5 and 2.25. */
    if (__truncsfhf2(3.5f) != 0x4300 || __extendhfsf2(0x4080) != 2.25f) return 2;

#ifdef __aarch64__
    volatile unsigned long n = 40;
    if (__atomic_fetch_add(&n, 2ul, __ATOMIC_ACQ_REL) != 40 || n != 42) return 3;
#endif

    volatile __bf16 bf = __truncsfbf2(5.5f);
    if (bf != 5.5f || __extendbfsf2((__bf16)4.25f) != 4.25f) return 4;
    return 0;
}
