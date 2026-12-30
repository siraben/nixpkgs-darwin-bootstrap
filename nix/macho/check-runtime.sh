# shellcheck shell=bash
# Cross the C/C++ boundary, fetch a real integer helper from libgcc and
# unwind through a destructor. The standard string test also exercises
# archive extraction, but never needs to look up a frame at run time.
: "${out:?}"
cat > divide.c << 'EOF_C'
extern __int128 __divti3(__int128, __int128);
int answer(void)
{
    return __divti3(126, 3);
}
EOF_C
cat > unwind.cc << 'EOF_CXX'
extern "C" int answer(void);

int live;
struct Guard
{
    Guard() { ++live; }
    ~Guard() { --live; }
};

static Guard outer;
static void raise_answer()
{
    Guard inner;
    throw answer();
}

int main()
{
    try
    {
        raise_answer();
    }
    catch (int value)
    {
        return value == 42 && live == 1 ? 0 : 1;
    }
    return 2;
}
EOF_CXX
"$out/bin/gcc" -c divide.c -o divide.o
"$out/bin/g++" unwind.cc divide.o -Wl,-map,unwind.map,-no_compact_unwind -o unwind
grep -Fq 'libgcc.a(_divdi3.o)' unwind.map
grep -Fq 'libgcc.a(unwind-dw2-fde-darwin.o)' unwind.map
./unwind
