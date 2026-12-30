/* dyld looks up exported names in a compact prefix tree. Each edge
 * contributes a nonempty string. A node may both finish one symbol and
 * have children, e.g. the node for _get in {_get, _getenv, _getpid}. */
#include "ld.h"

typedef struct node Node;
struct node
{
    const char *label;
    unsigned length, offset;
    Symbol *symbol;
    Node *child, *sibling, *next;
};

static Node root, *last = &root;

static Node *node(const char *label, unsigned length)
{
    Node *n = allocate(1, sizeof(Node));
    n->label = label;
    n->length = length;
    last->next = n;
    last = n;
    return n;
}

static void insert(Symbol *s)
{
    const char *name = s->name;
    if (!*name) fail("empty export name", NULL);
    Node *parent = &root;
    while (*name)
    {
        Node **edge = &parent->child;
        while (*edge && *(*edge)->label != *name)
            edge = &(*edge)->sibling;
        if (!*edge)
        {
            *edge = node(name, strlen(name));
            parent = *edge;
            break;
        }
        Node *n = *edge;
        unsigned common = 1;
        while (common < n->length && n->label[common] == name[common])
            common++;
        if (common < n->length)
        {
            /* Split the existing edge at the first differing byte. */
            Node *prefix = node(name, common);
            prefix->sibling = n->sibling;
            prefix->child = n;
            n->sibling = NULL;
            n->length -= common;
            n->label += common;
            *edge = prefix;
        }
        parent = *edge;
        name += common;
    }
    parent->symbol = s;
}

static void write_node(Buffer *b, Node *n)
{
    /* The terminal payload is a flag byte and a ULEB image offset. */
    unsigned size = b->size;
    byte(b, 0);
    Symbol *s = n->symbol;
    if (s)
    {
        unsigned flags = s->kind == ABSOLUTE ? 2 : 0;
        byte(b, flags | (s->weak ? 4 : 0));
        uleb(b, s->kind == ABSOLUTE ? s->value : address(s) - image_base);
        b->data[size] = b->size - size - 1;
    }
    unsigned count = b->size;
    byte(b, 0);
    for (Node *c = n->child; c; c = c->sibling)
    {
        b->data[count]++;
        append(b, c->label, c->length);
        byte(b, 0);
        uleb(b, c->offset);
    }
}

void exports(Buffer *b)
{
    for (Symbol *s = globals; s; s = s->next)
        if (s->kind != IMPORT && !s->hidden) insert(s);

    /* A larger child offset can add a byte to its parent's encoding.
     * Starting at zero, offsets only grow. Stop once they all agree. */
    int changed;
    do
    {
        b->size = 0;
        changed = 0;
        for (Node *n = &root; n; n = n->next)
        {
            if (n->offset != b->size) changed = 1;
            n->offset = b->size;
            write_node(b, n);
        }
    } while (changed);
}
