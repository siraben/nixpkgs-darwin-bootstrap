# Bootstrap the programs that GNU configure scripts and GCC's table
# generators will run. Nothing here needs a working sed, awk or grep.
CC = tcc-darwin-cc
programs = bin/sed bin/grep bin/egrep bin/fgrep bin/yacc bin/gawk
all: $(programs)

%.o: %.c
	$(CC) $(CPPFLAGS) -c $< -o $@

# sed 4.0.9 includes its own regular expression engine and getline.
sed_objects = $(addprefix sed/lib/,getline.o getopt.o getopt1.o utils.o \
              regex.o obstack.o strverscmp.o) \
              $(addprefix sed/sed/,compile.o execute.o regexp.o fmt.o sed.o)
sed/%.o: CPPFLAGS = -Ised -Ised/lib -include sed/config.h
bin/sed: $(sed_objects)
	$(CC) $^ -o $@

# grep 2.4 selects the default matcher at link time. A symlink to
# plain grep would silently give egrep and fgrep the wrong syntax.
grep_objects = $(addprefix grep/src/,grep.o dfa.o kwset.o obstack.o regex.o \
               stpcpy.o savedir.o getopt.o getopt1.o search.o)
grep/%.o: CPPFLAGS = -include stdlib.h -include string.h \
                     -DHAVE_MEMCPY -DHAVE_MEMMOVE \
                     -DSTDC_HEADERS -DHAVE_DIRENT_H -DHAVE_UNISTD_H \
                     -DHAVE_STRING_H -DHAVE_STRERROR -DREGEX_MALLOC \
                     -DPACKAGE=\"grep\" -DVERSION=\"2.4\"
bin/grep bin/egrep bin/fgrep: bin/%: grep/src/%mat.o $(grep_objects)
	$(CC) $^ -o $@

# OpenBSD yacc has a handwritten parser. Its only dependency here is
# getopt, which we can compile from Gawk before generating its parser.
yacc_objects = $(addprefix yacc/,closure.o error.o lalr.o lr0.o main.o \
               mkpar.o output.o reader.o skeleton.o symtab.o verbose.o \
               warshall.o portable.o)
yacc/%.o: CPPFLAGS = -Iyacc -D__dead= -D__unused= -include getopt.h
bin/yacc: $(yacc_objects) gawk/getopt.o
	$(CC) $^ -o $@

# Generate a fresh translation unit so the rule cannot pick up awktab.c
# or depend on the timestamps in the release tarball.
gawk/parser.c: gawk/awk.y bin/yacc
	TMPDIR=. bin/yacc -o $@ $<
gawk_objects = $(addprefix gawk/,alloca.o array.o parser.o builtin.o dfa.o \
               eval.o field.o getopt.o getopt1.o gawkmisc.o io.o main.o \
               msg.o node.o random.o re.o regex.o version.o)
gawk/%.o: CPPFLAGS = -Igawk -include gawk/config.h
bin/gawk: $(gawk_objects) math.o
	$(CC) $^ -o $@
