/* Resolve cross-object references to <symbol>_plus_<hex>. Record the
 * references, remove existing definitions, then insert missing labels
 * at the appropriate byte offsets. Tokenize the input on each pass so
 * very long M1 data lines never need to be stored or preprocessed. */
#include "boot-stream.h"

/* ---------- small string hash set ---------- */
#define NB 65536
typedef struct SNode { char *key; struct SNode *next; } SNode;
static SNode **set_refd, **set_defd;

static unsigned hash_str(const char *s) {
	unsigned h = 5381; int c;
	while ((c = (unsigned char) *s++)) h = ((h << 5) + h) + c;
	return h & (NB - 1);
}
static int set_has(SNode **t, const char *k) {
	SNode *n = t[hash_str(k)];
	for (; n; n = n->next) if (strcmp(n->key, k) == 0) return 1;
	return 0;
}
static void set_add(SNode **t, const char *k) {
	unsigned h = hash_str(k);
	SNode *n = t[h];
	for (; n; n = n->next) if (strcmp(n->key, k) == 0) return;
	n = malloc(sizeof(SNode));
	n->key = strdup(k);
	n->next = t[h];
	t[h] = n;
}

/* ---------- string -> string map (need: base -> " hex1 hex2 ...") ---------- */
typedef struct MNode { char *key, *val; struct MNode *next; } MNode;
static MNode **need;
static int nneed;
static MNode *need_find(const char *k) {
	MNode *n = need[hash_str(k)];
	for (; n; n = n->next) if (strcmp(n->key, k) == 0) return n;
	return NULL;
}
static void need_append(const char *base, const char *hex) {
	unsigned h = hash_str(base);
	MNode *n = need[h];
	for (; n; n = n->next) if (strcmp(n->key, base) == 0) break;
	if (!n) {
		n = malloc(sizeof(MNode));
		n->key = strdup(base);
		n->val = strdup("");
		n->next = need[h];
		need[h] = n;
	}
	{
		size_t l = strlen(n->val);
		char *v = malloc(l + 1 + strlen(hex) + 1);
		memcpy(v, n->val, l);
		v[l] = ' ';
		strcpy(v + l + 1, hex);
		free(n->val);
		n->val = v;
	}
}

/* ---------- long -> string map (sched: position -> "\x01lab1\x01lab2") ------ */
typedef struct LNode { long key; char *val; struct LNode *next; } LNode;
static LNode **sched;
static LNode *sched_find(long k) {
	LNode *n = sched[(unsigned long) k & (NB - 1)];
	for (; n; n = n->next) if (n->key == k) return n;
	return NULL;
}
static void sched_append(long k, const char *lab) {
	unsigned idx = (unsigned long) k & (NB - 1);
	LNode *n = sched[idx];
	for (; n; n = n->next) if (n->key == k) break;
	if (!n) {
		n = malloc(sizeof(LNode));
		n->key = k;
		n->val = strdup("");
		n->next = sched[idx];
		sched[idx] = n;
	}
	{
		size_t l = strlen(n->val);
		char *v = malloc(l + 1 + strlen(lab) + 1);
		memcpy(v, n->val, l);
		v[l] = '\x01';
		strcpy(v + l + 1, lab);
		free(n->val);
		n->val = v;
	}
}
static void sched_delete(long k) {
	unsigned idx = (unsigned long) k & (NB - 1);
	LNode **pp = &sched[idx], *n;
	while ((n = *pp)) {
		if (n->key == k) { *pp = n->next; free(n->val); free(n); return; }
		pp = &n->next;
	}
}

/* ---------- token helpers ---------- */
static int tokbytes(const char *t) {
	switch (t[0]) {
	case '!': return 1;
	case '&': case '%': return 4;
	case '@': case '$': return 2;
	case '~': return 3;
	default:  return 0;
	}
}
static long h2i(const char *s) {
	long v = 0; int c;
	for (; (c = *s); s++) {
		int d;
		if (c >= '0' && c <= '9') d = c - '0';
		else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
		else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
		else break;
		v = v * 16 + d;
	}
	return v;
}
/* label ends with _plus_<hex>? return offset of "_plus_" (0-based) or -1 */
static long plus_pos(const char *lab) {
	size_t n = strlen(lab), i;
	const char *p = NULL, *q = lab;
	while ((q = strstr(q, "_plus_")) != NULL) { p = q; q += 6; }  /* LAST _plus_ */
	if (!p) return -1;
	i = (p - lab) + 6;
	if (i >= n) return -1;                       /* nothing after _plus_ */
	for (; i < n; i++) {
		char c = lab[i];
		if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
			return -1;                           /* not all-hex suffix */
	}
	return p - lab;
}

/* read one whitespace-delimited token from f into buf; returns length, or -1 at
 * EOF.  Skips leading spaces/tabs/newlines (matches awk's FS=/[ \t]+/ over
 * records: empty fields are ignored by the caller anyway). */
static int next_token(FILE *f, char *buf, int cap) {
	int c, n = 0;
	do { c = stream_get(f); } while (c == ' ' || c == '\t' || c == '\n');
	if (c == EOF) return -1;
	while (c != EOF && c != ' ' && c != '\t' && c != '\n') {
		if (n >= cap - 1) stream_fail("synth-inject: token too long");
		buf[n++] = (char) c;
		c = stream_get(f);
	}
	buf[n] = '\0';
	return n;
}

#define TOKEN_SIZE (1 << 20)
static char *tokbuf;

static void restart(FILE *f) {
    if (fseek(f, 0, SEEK_SET) != 0) stream_fail("synth-inject: cannot rewind");
    stream_reset();
}

static void emit(const char *token) {
    stream_string(token);
    stream_put('\n');
}

static void flush_at(long pos) {
    LNode *node = sched_find(pos);
    char *p;
    if (!node) return;
    p = node->val;
    while (*p) {
        char *label;
        while (*p == '\x01') p++;
        if (!*p) break;
        label = p;
        while (*p && *p != '\x01') p++;
        if (*p) *p++ = 0;
        stream_put(':');
        emit(label);
    }
    sched_delete(pos);
}

int main(int argc, char **argv) {
	FILE *f;
	long pos = 0;
	if (argc != 2) { fprintf(stderr, "usage: synth-inject <combined.M1>\n"); return 2; }
	tokbuf = checked_alloc(TOKEN_SIZE);
	set_refd = calloc(NB, sizeof(*set_refd));
	set_defd = calloc(NB, sizeof(*set_defd));
	need = calloc(NB, sizeof(*need));
	sched = calloc(NB, sizeof(*sched));
	if (!set_refd || !set_defd || !need || !sched) stream_fail("synth-inject: out of memory");
	f = fopen(argv[1], "rb");
	if (!f) { fprintf(stderr, "synth-inject: cannot open %s\n", argv[1]); return 1; }

	/* pass A1: referenced _plus_ labels */
	while (next_token(f, tokbuf, TOKEN_SIZE) >= 0) {
		char c = tokbuf[0];
		if (c == '&' || c == '%') {
			char *lab = tokbuf + 1, *gt = strchr(lab, '>');
			if (gt) *gt = '\0';                  /* strip >base suffix */
			if (plus_pos(lab) >= 0) set_add(set_refd, lab);
		}
	}
	/* pass A2: which referenced labels are defined */
	restart(f);
	while (next_token(f, tokbuf, TOKEN_SIZE) >= 0) {
		if (tokbuf[0] == ':') {
			char *lab = tokbuf + 1;
			if (set_has(set_refd, lab)) set_add(set_defd, lab);
		}
	}
	/* needed = refd \ defd, indexed by base symbol */
	{
		int b;
		for (b = 0; b < NB; b++) {
			SNode *n;
			for (n = set_refd[b]; n; n = n->next) {
				long pp;
				if (set_has(set_defd, n->key)) continue;
				pp = plus_pos(n->key);
				if (pp >= 0) {
					char base[1 << 16];
					memcpy(base, n->key, pp);
					base[pp] = '\0';
					need_append(base, n->key + pp + 6);
					nneed++;
				}
			}
		}
	}

	/* Emit one token per line. A label consumes no bytes. */
	restart(f);
	while (next_token(f, tokbuf, TOKEN_SIZE) >= 0) {
		int bytes = tokbytes(tokbuf);
		MNode *m;
		char *p;
		if (nneed && (tokbuf[0] == ':' || bytes)) flush_at(pos);
		emit(tokbuf);
		pos += bytes;
		if (!nneed || tokbuf[0] != ':') continue;
		m = need_find(tokbuf + 1);
		if (!m) continue;
		p = m->val;
		while (*p) {
			char *start, *lab, save;
			size_t size;
			while (*p == ' ') p++;
			if (!*p) break;
			start = p;
			while (*p && *p != ' ') p++;
			save = *p;
			*p = 0;
			size = strlen(tokbuf + 1) + strlen(start) + 7;
			lab = checked_alloc(size);
			strcpy(lab, tokbuf + 1);
			strcat(lab, "_plus_");
			strcat(lab, start);
			sched_append(pos + h2i(start), lab);
			*p = save;
		}
	}
	flush_at(pos);
	stream_flush();
	fclose(f);
	return 0;
}
