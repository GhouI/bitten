/* Shared by demangle.c (mangled names to a tree), resolve.c (the tree to
 * metadata) and type_names.c (printing). */
#ifndef BITTEN_DEMANGLE_H
#define BITTEN_DEMANGLE_H
#include "sw_map.h"
#include "swift_internal.h"

#define RT(type, var, sym)          \
    static __typeof__(type) var;    \
    if (!var) var = (type)sw_rt(sym);

struct chunk {
    struct chunk *next;
    size_t used, cap;
    _Alignas(16) char data[];
};
struct arena {
    struct chunk *head;
};

enum {
    NK_IDENT,      /* text */
    NK_MODULE,     /* text */
    NK_NOMINAL,    /* by name: sub = V C O P a; kids: context, identifier */
    NK_CTX,        /* symbolic reference to a context descriptor: ptr */
    NK_OBJC_PROTO, /* ptr = Objective-C protocol object */
    NK_ACCESSOR,   /* ptr = function returning metadata from generic args */
    NK_STD,        /* standard library type/protocol: sub = letter, a = 1 for Sc* */
    NK_BOUND,      /* kids[0] = nominal, then one NK_LIST of arguments per level, outermost first */
    NK_TUPLE,      /* kids: NK_ELEM */
    NK_ELEM,       /* text = label or NULL, a = variadic; kids[0] = type */
    NK_FUNC,       /* sub = kind (see FN_*), a = flags; kids[0] = result, kids[1] = params */
    NK_PARAMFLAG,  /* a = parameter flags (ownership etc.); kids[0] = type */
    NK_METATYPE,
    NK_EXIST_METATYPE,
    NK_EXIST,      /* a = class bound, b = has superclass (kids[0]); then protocols */
    NK_GPARAM,     /* a = depth, b = index */
    NK_DEPMEMBER,  /* kids: base, identifier, protocol (optional) */
    NK_BUILTIN,    /* text = mangling after 'B' (e.g. "i64_") */
    NK_OPAQUE,     /* a = ordinal; kids[0] = opaque descriptor, then arguments */
    NK_STORAGE,    /* sub = w (weak) o (unowned) u (unowned(unsafe)); kids[0] */
    NK_EMPTY,      /* 'y' */
    NK_FIRST,      /* '_' */
    NK_VARIADIC,   /* 'd' */
    NK_FLAG,       /* function annotation: a = FL_*, kids[0] = global actor/thrown type */
    NK_EXT,        /* extension context: kids: module, extended type */
    NK_LIST,       /* generic arguments of one level */
    NK_PRIVATE,    /* private declaration name: text = name, kids[0] = discriminator */
    NK_PACK,       /* a pack of types (QP): kids are the element types */
    NK_XSHAPE,     /* ptr = extended existential shape (unique) */
    NK_XEXIST,     /* extended existential (any P<T>): ptr = unique shape; kids = generalization arguments */
    NK_CONFREF,    /* a protocol conformance reference (protocol and module): not a type */
    NK_CONF,       /* a protocol conformance (concrete or dependent): not a type */
};
enum { FL_THROWS = 1, FL_ASYNC = 2, FL_SENDABLE = 4, FL_GLOBAL_ACTOR = 8, FL_TYPED_THROWS = 16,
       FL_OTHER = 32 };
enum { FN_SWIFT, FN_NOESCAPE, FN_BLOCK, FN_C, FN_THIN, FN_AUTOCLOSURE, FN_AUTOCLOSURE_NOESCAPE };

struct node {
    uint8_t kind;
    char sub;
    uint16_t nkids, capkids;
    uint32_t a, b;
    const void *ptr;
    const char *text;
    struct node **kids;
};

struct parser {
    const char *p, *end;
    struct arena *ar;
    struct node **stack;
    unsigned nstack, capstack;
    struct node **subs;
    unsigned nsubs, capsubs;
    const char *words[26];
    unsigned wordlen[26], nwords;
    const char *err;
};

/* Standard substitutions: letter -> (kind, name). Concurrency types follow
 * "Sc". Resolution goes through the exported symbols of the standard
 * library ($sSiN, $sSqMn, $sSQMp...), so these resolve as soon as a
 * standard library provides them. */
struct stdtype {
    char letter, kind;
    const char *name;
};

struct sbuf {
    char *s;
    size_t n, cap;
    int key; /* printing a lookup key: extensions print as the type they extend */
};

/* A resolved protocol: a Swift descriptor, or an Objective-C protocol with
 * the low bit set (the runtime's ProtocolDescriptorRef encoding). */
typedef uintptr_t proto_ref;
#define PROTO_OBJC 1

/* demangle.c */
void *sw_arena_alloc(struct arena *a, size_t n);
void sw_arena_free(struct arena *a);
const struct stdtype *sw_std_lookup(const struct node *n);
int sw_wrap(struct parser *P, int kind, char sub, uint32_t a);
struct node *sw_parse(struct parser *P, struct arena *ar, const char *name, size_t len);

/* resolve.c */
void *sw_rt(const char *name);

/* type_names.c */
void sw_sb_putn(struct sbuf *b, const char *s, size_t n);
void sw_sb_puts(struct sbuf *b, const char *s);
char *sw_sb_take(struct sbuf *b);
const sw_context_descriptor *sw_ctx_parent(const sw_context_descriptor *c);
void sw_print_ctx(struct sbuf *b, const sw_context_descriptor *c);
void sw_print_node(struct sbuf *b, const struct node *n);

#endif
