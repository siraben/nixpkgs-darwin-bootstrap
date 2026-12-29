# Link the two programs directly from their objects. Making libstuff.a
# first would require the very archiver we are building.
common = allocate.o diagnostics.o execute.o fatals.o unix_standard_mode.o
archive = append archive ar contents delete extract misc move print replace
index = apple_version.o arch.o arch_usage.o args.o bytesex.o depinfo.o \
        errors.o get_arch_from_host.o get_toc_byte_sex.o ofile.o \
        ofile_error.o print.o rnd.o set_arch_flag_name.o swap_headers.o \
        version_number.o write64.o

# cctools uses Apple's visibility keyword and the EFI image structures.
# The two availability tests in libtool.c ask for macOS 10.12. Our
# deployment target is 10.15, where both calls are always available.
CPPFLAGS = -Iinclude -I$(src)/include -I$(src)/include/stuff \
           -D_DARWIN_C_SOURCE -D__private_extern__=extern -DEFI_SUPPORT
CFLAGS = -std=gnu11 -O2 -g0 -Wno-deprecated
libtool.o: CPPFLAGS += '-D__builtin_available(...)=1'

all: ar ranlib

ar: $(archive:%=ar-%.o) $(common)
	$(CC) -o $@ $^

ranlib: libtool.o $(common) $(index)
	$(CC) -o $@ $^

ar-%.o: $(src)/ar/%.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

libtool.o: $(src)/misc/libtool.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@

%.o: $(src)/libstuff/%.c
	$(CC) $(CPPFLAGS) $(CFLAGS) -c $< -o $@
