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

# Resolve a function through a stub and its data through the GOT. Both
# accesses must refer to the same variable after dyld slides the library.
# Repeat across an SDK framework by reading CoreFoundation’s true value.
cat > shared.c << 'EOF_C'
extern const void *kCFBooleanTrue;
extern unsigned char CFBooleanGetValue(const void *);
int value = 40;
int *address = &value;
int read_value(void) { return *address + CFBooleanGetValue(kCFBooleanTrue); }
EOF_C
cat > client.c << 'EOF_C'
extern int value;
extern int read_value(void);
int main(void)
{
    if (read_value() != 41) return 1;
    value++;
    return read_value() != 42;
}
EOF_C
"$out/bin/gcc" -fPIC -dynamiclib -install_name @rpath/libvalue.dylib \
    shared.c -framework CoreFoundation -o libvalue.dylib
"$out/bin/gcc" client.c -L. -lvalue -Wl,-rpath,@loader_path -o client
./client
