/* Mangled type names -> type metadata.
 *
 * The compiler embeds type names in binaries in its mangling (field types,
 * associated type witnesses, generic requirements, the arguments of
 * __swift_instantiateConcreteTypeFromMangledName), with "symbolic
 * references" in place of names wherever it can: a byte 0x01-0x17 followed
 * by a 32-bit offset, relative to the offset's own address, to a context
 * descriptor or accessor function. Turning such a name into metadata is the
 * runtime's job (swift_getTypeByMangledNameInContext and friends).
 *
 * The mangling is postfix: operands come first, so parsing pushes nodes on
 * a stack and each operator pops its operands, the same shape as the
 * grammar in the Swift repository's docs/ABI/Mangling.rst. Parsing builds a
 * small tree (in an arena freed after each lookup), which is then either
 * resolved to metadata against a generic environment or printed. Only the
 * type grammar is handled; names of functions and other entities are not
 * needed by the runtime.
 *
 * Backreferences ("substitutions", `A` + index) refer to earlier nodes; which
 * nodes count is part of the mangling and is reproduced exactly: identifiers,
 * nominal types, context symbolic references, bound generic types, `Sg` and
 * dependent member types. */
#define _GNU_SOURCE
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "demangle.h"

/* Whether [p, p+n) is mapped. */
static int readable_ptr(const void *p, size_t n) {
    if ((uintptr_t)p < 4096 || (uintptr_t)p >= (1ULL << 47)) return 0;
    long pg = sysconf(_SC_PAGESIZE);
    uintptr_t start = (uintptr_t)p & ~(uintptr_t)(pg - 1), end = ((uintptr_t)p + n + (uintptr_t)pg - 1) & ~(uintptr_t)(pg - 1);
    unsigned char vec[4];
    size_t pages = (end - start) / (size_t)pg;
    if (pages > 4) pages = 4;
    return mincore((void *)start, pages * (size_t)pg, vec) == 0;
}
/* A readable C identifier (protocol names). */
static int is_identifier(const char *s) {
    if (!readable_ptr(s, 1)) return 0;
    for (int i = 0; i < 256; i++) {
        if (((uintptr_t)(s + i) & 4095) == 0 && !readable_ptr(s + i, 1)) return 0;
        char c = s[i];
        if (!c) return i > 0;
        if (!(c == '_' || c == '.' || (c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))) return 0;
    }
    return 0;
}

/* ---- arena ------------------------------------------------------------------ */

void *sw_arena_alloc(struct arena *a, size_t n) {
    n = (n + 15) & ~(size_t)15;
    if (!a->head || a->head->used + n > a->head->cap) {
        size_t cap = n > 8192 ? n : 8192;
        struct chunk *c = malloc(sizeof *c + cap);
        c->next = a->head;
        c->used = 0;
        c->cap = cap;
        a->head = c;
    }
    void *p = a->head->data + a->head->used;
    a->head->used += n;
    memset(p, 0, n);
    return p;
}
void sw_arena_free(struct arena *a) {
    while (a->head) {
        struct chunk *n = a->head->next;
        free(a->head);
        a->head = n;
    }
}

/* ---- the tree --------------------------------------------------------------- */

static struct node *mk(struct parser *P, int kind) {
    struct node *n = sw_arena_alloc(P->ar, sizeof *n);
    n->kind = kind;
    return n;
}
static void add_kid(struct parser *P, struct node *n, struct node *k) {
    if (n->nkids == n->capkids) {
        unsigned cap = n->capkids ? n->capkids * 2 : 4;
        struct node **nk = sw_arena_alloc(P->ar, cap * sizeof *nk);
        if (n->nkids) memcpy(nk, n->kids, n->nkids * sizeof *nk);
        n->kids = nk;
        n->capkids = cap;
    }
    n->kids[n->nkids++] = k;
}
static void reverse_kids(struct node *n, unsigned from) {
    for (unsigned i = from, j = n->nkids; i + 1 < j; i++, j--) {
        struct node *t = n->kids[i];
        n->kids[i] = n->kids[j - 1];
        n->kids[j - 1] = t;
    }
}
static char *astrndup(struct parser *P, const char *s, size_t n) {
    char *d = sw_arena_alloc(P->ar, n + 1);
    memcpy(d, s, n);
    return d;
}

static void push(struct parser *P, struct node *n) {
    if (P->nstack == P->capstack) {
        unsigned cap = P->capstack ? P->capstack * 2 : 32;
        struct node **s = sw_arena_alloc(P->ar, cap * sizeof *s);
        if (P->nstack) memcpy(s, P->stack, P->nstack * sizeof *s);
        P->stack = s;
        P->capstack = cap;
    }
    P->stack[P->nstack++] = n;
}
static void add_sub(struct parser *P, struct node *n) {
    if (P->nsubs == P->capsubs) {
        unsigned cap = P->capsubs ? P->capsubs * 2 : 16;
        struct node **s = sw_arena_alloc(P->ar, cap * sizeof *s);
        if (P->nsubs) memcpy(s, P->subs, P->nsubs * sizeof *s);
        P->subs = s;
        P->capsubs = cap;
    }
    P->subs[P->nsubs++] = n;
}
static struct node *top(struct parser *P) { return P->nstack ? P->stack[P->nstack - 1] : NULL; }
static struct node *pop(struct parser *P) { return P->nstack ? P->stack[--P->nstack] : NULL; }
static struct node *pop_kind(struct parser *P, int kind) {
    struct node *t = top(P);
    return t && t->kind == kind ? pop(P) : NULL;
}

static int ctx_kind_of(const struct node *n) {
    return n->kind == NK_CTX ? (int)sw_ctx_kind(((const sw_context_descriptor *)n->ptr)->flags) : -1;
}

static const struct stdtype std_types[] = {
    {'A', 'V', "AutoreleasingUnsafeMutablePointer"}, {'a', 'V', "Array"},
    {'B', 'P', "BinaryFloatingPoint"}, {'b', 'V', "Bool"}, {'D', 'V', "Dictionary"},
    {'d', 'V', "Double"}, {'E', 'P', "Encodable"}, {'e', 'P', "Decodable"},
    {'F', 'P', "FloatingPoint"}, {'f', 'V', "Float"}, {'G', 'P', "RandomNumberGenerator"},
    {'H', 'P', "Hashable"}, {'h', 'V', "Set"}, {'I', 'V', "DefaultIndices"}, {'i', 'V', "Int"},
    {'J', 'V', "Character"}, {'j', 'P', "Numeric"}, {'K', 'P', "BidirectionalCollection"},
    {'k', 'P', "RandomAccessCollection"}, {'L', 'P', "Comparable"}, {'l', 'P', "Collection"},
    {'M', 'P', "MutableCollection"}, {'m', 'P', "RangeReplaceableCollection"},
    {'N', 'V', "ClosedRange"}, {'n', 'V', "Range"}, {'O', 'V', "ObjectIdentifier"},
    {'P', 'V', "UnsafePointer"}, {'p', 'V', "UnsafeMutablePointer"}, {'Q', 'P', "Equatable"},
    {'q', 'O', "Optional"}, {'R', 'V', "UnsafeBufferPointer"}, {'r', 'V', "UnsafeMutableBufferPointer"},
    {'S', 'V', "String"}, {'s', 'V', "Substring"}, {'T', 'P', "Sequence"}, {'t', 'P', "IteratorProtocol"},
    {'U', 'P', "UnsignedInteger"}, {'u', 'V', "UInt"}, {'V', 'V', "UnsafeRawPointer"},
    {'v', 'V', "UnsafeMutableRawPointer"}, {'W', 'V', "UnsafeRawBufferPointer"},
    {'w', 'V', "UnsafeMutableRawBufferPointer"}, {'X', 'P', "RangeExpression"}, {'x', 'P', "Strideable"},
    {'Y', 'P', "RawRepresentable"}, {'y', 'P', "StringProtocol"}, {'Z', 'P', "SignedInteger"},
    {'z', 'P', "BinaryInteger"}, {0, 0, 0}};
static const struct stdtype std_concurrency[] = {
    {'A', 'P', "Actor"}, {'C', 'V', "CheckedContinuation"}, {'c', 'V', "UnsafeContinuation"},
    {'E', 'V', "CancellationError"}, {'e', 'V', "UnownedSerialExecutor"}, {'F', 'P', "Executor"},
    {'f', 'P', "SerialExecutor"}, {'G', 'V', "TaskGroup"}, {'g', 'V', "ThrowingTaskGroup"},
    {'h', 'P', "TaskExecutor"}, {'I', 'P', "AsyncIteratorProtocol"}, {'i', 'P', "AsyncSequence"},
    {'J', 'V', "UnownedJob"}, {'M', 'C', "MainActor"}, {'P', 'V', "TaskPriority"},
    {'S', 'V', "AsyncStream"}, {'s', 'V', "AsyncThrowingStream"}, {'T', 'V', "Task"},
    {'t', 'V', "UnsafeCurrentTask"}, {0, 0, 0}};
const struct stdtype *sw_std_lookup(const struct node *n) {
    for (const struct stdtype *s = n->a ? std_concurrency : std_types; s->letter; s++)
        if (s->letter == n->sub) return s;
    return NULL;
}

static int is_proto(const struct node *n) {
    if (!n) return 0;
    switch (n->kind) {
    case NK_CTX: return ctx_kind_of(n) == SW_CTX_PROTOCOL;
    case NK_NOMINAL: return n->sub == 'P';
    case NK_STD: return sw_std_lookup(n) && sw_std_lookup(n)->kind == 'P';
    case NK_OBJC_PROTO: return 1;
    default: return 0;
    }
}
static int is_type(const struct node *n) {
    if (!n) return 0;
    switch (n->kind) {
    case NK_CTX: {
        int k = ctx_kind_of(n);
        return k == SW_CTX_CLASS || k == SW_CTX_STRUCT || k == SW_CTX_ENUM;
    }
    case NK_NOMINAL: return n->sub != 'P';
    case NK_STD: return sw_std_lookup(n) && sw_std_lookup(n)->kind != 'P';
    case NK_ACCESSOR: case NK_BOUND: case NK_TUPLE: case NK_FUNC: case NK_PARAMFLAG: case NK_PACK:
    case NK_METATYPE: case NK_EXIST_METATYPE: case NK_EXIST: case NK_GPARAM: case NK_DEPMEMBER:
    case NK_BUILTIN: case NK_OPAQUE: case NK_STORAGE: case NK_XEXIST:
        return 1;
    default: return 0;
    }
}
static struct node *pop_type(struct parser *P) { return is_type(top(P)) ? pop(P) : NULL; }
static struct node *pop_proto(struct parser *P) { return is_proto(top(P)) ? pop(P) : NULL; }

static int fail(struct parser *P, const char *why) {
    if (!P->err) P->err = why;
    return -1;
}

/* ---- lexical pieces ------------------------------------------------------- */
static int peek(struct parser *P) { return P->p < P->end ? (unsigned char)*P->p : -1; }
static int next(struct parser *P) { return P->p < P->end ? (unsigned char)*P->p++ : -1; }
static int next_if(struct parser *P, char c) {
    if (peek(P) == (unsigned char)c) {
        P->p++;
        return 1;
    }
    return 0;
}
static int is_digit(int c) { return c >= '0' && c <= '9'; }
static int is_lower(int c) { return c >= 'a' && c <= 'z'; }
static int is_upper(int c) { return c >= 'A' && c <= 'Z'; }

/* NATURAL: decimal digits; -1 if none. */
static long natural(struct parser *P) {
    if (!is_digit(peek(P))) return -1;
    long n = 0;
    while (is_digit(peek(P))) {
        n = n * 10 + (next(P) - '0');
        if (n > 1 << 24) return -1;
    }
    return n;
}
/* INDEX ::= '_' (0) | NATURAL '_' (N+1) */
static long mindex(struct parser *P) {
    if (next_if(P, '_')) return 0;
    long n = natural(P);
    if (n < 0 || !next_if(P, '_')) return -1;
    return n + 1;
}

/* Identifiers record their words (runs starting at a letter, split at
 * lower->upper transitions and underscores) so later identifiers can say
 * "0" + word indexes instead of repeating them. */
static int word_start(int c) { return c && !is_digit(c) && c != '_'; }
static int word_end(int c, int prev) { return c == '_' || c == 0 || (!is_upper(prev) && is_upper(c)); }
static void note_words(struct parser *P, const char *s, size_t n) {
    long start = -1;
    for (size_t i = 0; i <= n; i++) {
        int c = i < n ? (unsigned char)s[i] : 0;
        if (start >= 0 && word_end(c, (unsigned char)s[i - 1])) {
            if (i - start >= 2 && P->nwords < 26) {
                P->words[P->nwords] = s + start;
                P->wordlen[P->nwords++] = i - start;
            }
            start = -1;
        }
        if (start < 0 && word_start(c)) start = i;
    }
}
static int identifier(struct parser *P) {
    int words = 0;
    if (next_if(P, '0')) {
        if (peek(P) == '0') return fail(P, "punycode identifiers are not supported");
        words = 1;
    }
    /* With word substitutions: lower-case letters are word indexes, an
     * upper-case one is the last index, digits introduce a literal chunk and
     * '0' ends the identifier. */
    char buf[512];
    size_t len = 0;
    do {
        while (words && (is_lower(peek(P)) || is_upper(peek(P)))) {
            int c = next(P);
            unsigned w = is_lower(c) ? (unsigned)(c - 'a') : (unsigned)(c - 'A');
            if (is_upper(c)) words = 0;
            if (w >= P->nwords || len + P->wordlen[w] >= sizeof buf) return fail(P, "bad word substitution");
            memcpy(buf + len, P->words[w], P->wordlen[w]);
            len += P->wordlen[w];
        }
        if (next_if(P, '0')) break;
        long n = natural(P);
        if (n <= 0 || n > P->end - P->p || len + n >= sizeof buf) return fail(P, "bad identifier");
        memcpy(buf + len, P->p, n);
        len += n;
        note_words(P, P->p, n);
        P->p += n;
    } while (words);
    if (!len) return fail(P, "empty identifier");
    struct node *id = mk(P, NK_IDENT);
    id->text = astrndup(P, buf, len);
    add_sub(P, id);
    push(P, id);
    return 0;
}

/* ---- operators -------------------------------------------------------------- */
static int symbolic(struct parser *P, int kind) {
    if (P->p + 4 > P->end) return fail(P, "truncated symbolic reference");
    int32_t off;
    memcpy(&off, P->p, 4);
    const char *at = P->p;
    P->p += 4;
    const void *target = at + off;
    switch (kind) {
    case 0x01: case 0x02: {
        if (kind == 0x02) target = *(const void *const *)target;
        const sw_context_descriptor *c = target;
        if (!c) return fail(P, "unbound symbolic reference");
        const char *missing = dx_stub_name(c);
        if (missing) dx_fatal("swift: type descriptor %s is not implemented in bitten yet", missing);
        unsigned k = sw_ctx_kind(c->flags);
        /* An import nobody implements is bound to a code stub, which does
         * not look like a descriptor. */
        if (k > SW_CTX_OPAQUE_TYPE && (k < SW_CTX_CLASS || k > SW_CTX_ENUM))
            return fail(P, "symbolic reference to something that is not a descriptor (missing import?)");
        struct node *n = mk(P, NK_CTX);
        n->ptr = c;
        if (k != SW_CTX_OPAQUE_TYPE) add_sub(P, n);
        push(P, n);
        return 0;
    }
    case 0x09: {
        struct node *n = mk(P, NK_ACCESSOR);
        n->ptr = target;
        push(P, n);
        return 0;
    }
    case 0x0c: {
        /* Relative reference to an Objective-C protocol record (protocol_t:
         * isa, then the name) in the image. Its isa may not be bound, so
         * the runtime's protocol of that name stands for it. */
        RT(const void *(*)(const char *), getproto, "_objc_getProtocol");
        /* Either a protocol_t (isa, then the name), or a relative pointer
         * to the image's protocol reference (in __objc_protorefs), which
         * points at one. A name is believed only if it is readable memory
         * holding an identifier. */
        const char *name = NULL;
        const void *rec = target;
        if (readable_ptr(target, 16) && is_identifier(((const char *const *)target)[1])) {
            name = ((const char *const *)target)[1];
        } else {
            const char *at = (const char *)target;
            const void *const *ref = (const void *const *)(at + *(const int32_t *)at);
            if (readable_ptr(ref, 8)) {
                rec = *ref;
                if (readable_ptr(rec, 16) && is_identifier(((const char *const *)rec)[1])) {
                    name = ((const char *const *)rec)[1];
                    target = rec;
                }
            }
        }
        const void *proto = getproto && name ? getproto(name) : NULL;
        struct node *n = mk(P, NK_OBJC_PROTO);
        n->ptr = proto ? proto : target;
        push(P, n);
        return 0;
    }
    case 0x0a: case 0x0b: {
        /* An extended existential shape: unique, or a non-unique local copy
         * that the runtime uniques. */
        struct node *n = mk(P, NK_XSHAPE);
        n->ptr = kind == 0x0a ? target : sw_unique_extended_existential_shape(target);
        if (!n->ptr) return fail(P, "bad extended existential shape");
        push(P, n);
        return 0;
    }
    default:
        return fail(P, "unknown symbolic reference kind");
    }
}

static int nominal(struct parser *P, char kind) {
    struct node *name = pop(P);
    if (name && name->kind != NK_IDENT && name->kind != NK_PRIVATE) name = NULL;
    if (!name) return fail(P, "nominal type without a name");
    struct node *ctx = pop(P);
    if (!ctx) return fail(P, "nominal type without a context");
    if (ctx->kind == NK_IDENT) {
        struct node *m = mk(P, NK_MODULE);
        m->text = ctx->text;
        ctx = m;
    }
    if (ctx->kind != NK_MODULE && ctx->kind != NK_CTX && ctx->kind != NK_NOMINAL && ctx->kind != NK_STD &&
        ctx->kind != NK_EXT)
        return fail(P, "bad context for a nominal type");
    struct node *n = mk(P, NK_NOMINAL);
    n->sub = kind;
    add_kid(P, n, ctx);
    add_kid(P, n, name);
    add_sub(P, n);
    push(P, n);
    return 0;
}

/* context module 'E': an extension declared in `module` (not added to
 * the substitutions). */
static int extension(struct parser *P) {
    struct node *mod = pop(P);
    if (mod && mod->kind == NK_IDENT) {
        struct node *m = mk(P, NK_MODULE);
        m->text = mod->text;
        mod = m;
    }
    struct node *ty = pop(P);
    if (!mod || mod->kind != NK_MODULE || !ty ||
        !(ty->kind == NK_CTX || ty->kind == NK_NOMINAL || ty->kind == NK_STD))
        return fail(P, "bad extension context");
    struct node *e = mk(P, NK_EXT);
    add_kid(P, e, mod);
    add_kid(P, e, ty);
    push(P, e);
    return 0;
}

/* `y` list `_` list ... `G`: arguments of each generic level, innermost
 * level last in the text and first off the stack. */
static int bound_generic(struct parser *P) {
    struct node *levels[16];
    unsigned nlev = 0;
    for (;;) {
        if (nlev == 16) return fail(P, "too many generic levels");
        struct node *l = mk(P, NK_TUPLE);
        while (is_type(top(P))) add_kid(P, l, pop(P));
        reverse_kids(l, 0);
        levels[nlev++] = l;
        if (pop_kind(P, NK_EMPTY)) break;
        if (!pop_kind(P, NK_FIRST)) return fail(P, "bad generic argument list");
    }
    struct node *nom = pop(P);
    if (!nom || !(nom->kind == NK_CTX || nom->kind == NK_NOMINAL || nom->kind == NK_STD))
        return fail(P, "generic arguments without a nominal type");
    struct node *b = mk(P, NK_BOUND);
    add_kid(P, b, nom);
    for (unsigned i = nlev; i-- > 0;) {
        levels[i]->kind = NK_LIST;
        add_kid(P, b, levels[i]);
    }
    add_sub(P, b);
    push(P, b);
    return 0;
}

static int tuple(struct parser *P) {
    struct node *t = mk(P, NK_TUPLE);
    if (!pop_kind(P, NK_EMPTY)) {
        int first;
        do {
            first = pop_kind(P, NK_FIRST) != NULL;
            struct node *e = mk(P, NK_ELEM);
            if (pop_kind(P, NK_VARIADIC)) e->a = 1;
            struct node *label = pop_kind(P, NK_IDENT);
            if (label) e->text = label->text;
            struct node *ty = pop_type(P);
            if (!ty) return fail(P, "tuple element is not a type");
            add_kid(P, e, ty);
            add_kid(P, t, e);
        } while (!first);
        reverse_kids(t, 0);
    }
    push(P, t);
    return 0;
}

static int function(struct parser *P, int kind) {
    struct node *f = mk(P, NK_FUNC);
    f->sub = kind;
    struct node *flag;
    while ((flag = pop_kind(P, NK_FLAG))) {
        f->a |= flag->a;
        if (flag->nkids) add_kid(P, f, flag); /* global actor / thrown type, kept after the params */
    }
    /* An empty list stands for () as parameters or result. */
    struct node *params = pop_kind(P, NK_EMPTY) ? mk(P, NK_TUPLE) : pop_type(P);
    struct node *result = pop_kind(P, NK_EMPTY) ? mk(P, NK_TUPLE) : pop_type(P);
    if (!params || !result) return fail(P, "bad function type");
    struct node **extra = f->kids;
    unsigned nextra = f->nkids;
    f->kids = NULL;
    f->nkids = f->capkids = 0;
    add_kid(P, f, result);
    add_kid(P, f, params);
    for (unsigned i = 0; i < nextra; i++) add_kid(P, f, extra[i]);
    push(P, f);
    return 0;
}

/* In protocol lists a protocol may also be written as context + name
 * without its 'P' (and is then not a substitution). */
static struct node *pop_list_proto(struct parser *P) {
    struct node *p = pop_proto(P);
    if (p) return p;
    struct node *name = pop_kind(P, NK_IDENT);
    struct node *ctx = name ? pop(P) : NULL;
    if (!ctx) return NULL;
    if (ctx->kind == NK_IDENT) {
        struct node *m = mk(P, NK_MODULE);
        m->text = ctx->text;
        ctx = m;
    }
    p = mk(P, NK_NOMINAL);
    p->sub = 'P';
    add_kid(P, p, ctx);
    add_kid(P, p, name);
    return p;
}

/* protocol-list ::= protocol '_' protocol* | 'y' */
static int protocol_list(struct parser *P, struct node *ex) {
    unsigned start = ex->nkids;
    if (pop_kind(P, NK_EMPTY)) return 0;
    int first;
    do {
        first = pop_kind(P, NK_FIRST) != NULL;
        struct node *p = pop_list_proto(P);
        if (!p) return fail(P, "bad protocol list");
        add_kid(P, ex, p);
    } while (!first);
    reverse_kids(ex, start);
    return 0;
}

static struct node *gparam(struct parser *P, unsigned depth, unsigned index) {
    struct node *n = mk(P, NK_GPARAM);
    n->a = depth;
    n->b = index;
    return n;
}
/* GENERIC-PARAM-INDEX ::= 'z' (0,0) | INDEX (0, N+1) | 'd' INDEX INDEX (M+1, N) */
static struct node *gparam_index(struct parser *P) {
    if (next_if(P, 'd')) {
        long d = mindex(P), i = d < 0 ? -1 : mindex(P);
        if (i < 0) return NULL;
        return gparam(P, d + 1, i);
    }
    if (next_if(P, 'z')) return gparam(P, 0, 0);
    long i = mindex(P);
    return i < 0 ? NULL : gparam(P, 0, i + 1);
}

/* assoc-type-name ::= identifier protocol? */
static struct node *assoc_name(struct parser *P, struct node **proto) {
    *proto = pop_proto(P);
    return pop_kind(P, NK_IDENT);
}
static struct node *depmember(struct parser *P, struct node *base, struct node *name, struct node *proto) {
    struct node *d = mk(P, NK_DEPMEMBER);
    add_kid(P, d, base);
    add_kid(P, d, name);
    if (proto) add_kid(P, d, proto);
    return d;
}
static int assoc_simple(struct parser *P, struct node *base) {
    struct node *proto, *name = assoc_name(P, &proto);
    if (!name) return fail(P, "bad associated type name");
    if (!base && !(base = pop_type(P))) return fail(P, "associated type without a base");
    struct node *d = depmember(P, base, name, proto);
    add_sub(P, d);
    push(P, d);
    return 0;
}
static int assoc_compound(struct parser *P, struct node *base) {
    struct node *names[16], *protos[16];
    unsigned n = 0;
    int first;
    do {
        first = pop_kind(P, NK_FIRST) != NULL;
        if (n == 16 || !(names[n] = assoc_name(P, &protos[n]))) return fail(P, "bad associated type path");
        n++;
    } while (!first);
    if (!base && !(base = pop_type(P))) return fail(P, "associated type without a base");
    while (n--) base = depmember(P, base, names[n], protos[n]);
    add_sub(P, base);
    push(P, base);
    return 0;
}

static int archetype(struct parser *P) {
    int c = next(P);
    switch (c) {
    case 'z': return assoc_simple(P, gparam(P, 0, 0));
    case 'Z': return assoc_compound(P, gparam(P, 0, 0));
    case 'y': case 'Y': {
        struct node *g = gparam_index(P);
        if (!g) return fail(P, "bad generic parameter index");
        return c == 'y' ? assoc_simple(P, g) : assoc_compound(P, g);
    }
    case 'x': return assoc_simple(P, NULL);
    case 'X': return assoc_compound(P, NULL);
    case 'o': {
        long ord = mindex(P);
        if (ord < 0) return fail(P, "bad opaque type ordinal");
        /* Generic arguments of the opaque type, as for 'G'. */
        struct node *levels[16];
        unsigned nlev = 0;
        for (;;) {
            if (nlev == 16) return fail(P, "too many generic levels");
            struct node *l = mk(P, NK_TUPLE);
            while (is_type(top(P))) add_kid(P, l, pop(P));
            reverse_kids(l, 0);
            levels[nlev++] = l;
            if (pop_kind(P, NK_EMPTY)) break;
            if (!pop_kind(P, NK_FIRST)) return fail(P, "bad opaque type arguments");
        }
        struct node *decl = pop(P);
        if (!decl || ctx_kind_of(decl) != SW_CTX_OPAQUE_TYPE)
            return fail(P, "opaque type without its descriptor");
        struct node *o = mk(P, NK_OPAQUE);
        o->a = ord;
        add_kid(P, o, decl);
        for (unsigned i = nlev; i-- > 0;)
            for (unsigned j = 0; j < levels[i]->nkids; j++) add_kid(P, o, levels[i]->kids[j]);
        add_sub(P, o);
        push(P, o);
        return 0;
    }
    case 'P': {
        /* A pack: its element types, listed as a tuple's are ('_' after
         * the first, 'y' for none). */
        struct node *pk = mk(P, NK_PACK);
        if (!pop_kind(P, NK_EMPTY)) {
            int first;
            do {
                first = pop_kind(P, NK_FIRST) != NULL;
                struct node *ty = pop_type(P);
                if (!ty) return fail(P, "pack element is not a type");
                add_kid(P, pk, ty);
            } while (!first);
            reverse_kids(pk, 0);
        }
        push(P, pk);
        return 0;
    }
    default:
        return fail(P, "unsupported archetype mangling");
    }
}

static int std_subst(struct parser *P) {
    long count = natural(P);
    if (count < 0) count = 1;
    int c = next(P);
    struct node *n = NULL;
    switch (c) {
    case 'o': case 'C':
        n = mk(P, NK_MODULE);
        n->text = c == 'o' ? "__C" : "__C_Synthesized";
        break;
    case 'g': {
        struct node *t = pop_type(P);
        if (!t) return fail(P, "Sg without a type");
        struct node *opt = mk(P, NK_STD), *l = mk(P, NK_LIST);
        opt->sub = 'q';
        n = mk(P, NK_BOUND);
        add_kid(P, n, opt);
        add_kid(P, l, t);
        add_kid(P, n, l);
        add_sub(P, n);
        break;
    }
    case 'c':
        n = mk(P, NK_STD);
        n->sub = next(P);
        n->a = 1;
        if (!sw_std_lookup(n)) return fail(P, "unknown concurrency substitution");
        break;
    default:
        n = mk(P, NK_STD);
        n->sub = c;
        if (!sw_std_lookup(n)) return fail(P, "unknown standard substitution");
    }
    while (count-- > 0) push(P, n);
    return 0;
}

static int multi_subst(struct parser *P) {
    long rep = -1;
    for (;;) {
        int c = next(P);
        if (is_lower(c) || is_upper(c)) {
            unsigned i = is_lower(c) ? c - 'a' : c - 'A';
            if (i >= P->nsubs) return fail(P, "substitution out of range");
            for (long k = 0; k < (rep < 1 ? 1 : rep); k++) push(P, P->subs[i]);
            if (is_upper(c)) return 0;
            rep = -1;
            continue;
        }
        if (c == '_') {
            /* "A_" is substitution 26, "A<n>_" substitution n + 27. */
            unsigned i = (unsigned)(rep + 27);
            if (i >= P->nsubs) {
                if (getenv("BITTEN_DEMANGLE_DUMP")) {
                    dx_log(1, "swift: substitution %u wanted, %u known; kinds:", i, P->nsubs);
                    for (unsigned k = 0; k < P->nsubs; k++) dx_log(1, "  sub %u kind %u", k, P->subs[k]->kind);
                }
                return fail(P, "substitution out of range");
            }
            push(P, P->subs[i]);
            return 0;
        }
        P->p--;
        if ((rep = natural(P)) < 0) return fail(P, "bad substitution");
    }
}

static int builtin(struct parser *P) {
    const char *s = P->p;
    int c = next(P);
    switch (c) {
    case 'i': case 'f':
        if (natural(P) < 0 || !next_if(P, '_')) return fail(P, "bad builtin");
        break;
    case 'b': case 'B': case 'c': case 'D': case 'd': case 'e': case 'I': case 'j': case 'o':
    case 'O': case 'p': case 't': case 'w':
        break;
    default:
        return fail(P, "unsupported builtin type");
    }
    struct node *n = mk(P, NK_BUILTIN);
    n->text = astrndup(P, s, P->p - s);
    push(P, n);
    return 0;
}

int sw_wrap(struct parser *P, int kind, char sub, uint32_t a) {
    struct node *t = pop_type(P);
    if (!t) return fail(P, "type operator without a type");
    struct node *n = mk(P, kind);
    n->sub = sub;
    n->a = a;
    add_kid(P, n, t);
    push(P, n);
    return 0;
}
static int flag(struct parser *P, uint32_t f, int with_type) {
    struct node *n = mk(P, NK_FLAG);
    n->a = f;
    if (with_type) {
        struct node *t = pop_type(P);
        if (!t) return fail(P, "annotation without a type");
        add_kid(P, n, t);
    }
    push(P, n);
    return 0;
}

static int special(struct parser *P) {
    int c = next(P);
    switch (c) {
    case 'j': {
        /* shape, generalization arguments..., Xj */
        unsigned i = P->nstack;
        while (i > 0 && P->stack[i - 1]->kind != NK_XSHAPE) i--;
        if (!i) return fail(P, "extended existential without a shape");
        struct node *x = mk(P, NK_XEXIST);
        x->ptr = P->stack[i - 1]->ptr;
        for (unsigned k = i; k < P->nstack; k++) {
            if (!is_type(P->stack[k])) return fail(P, "bad extended existential argument");
            add_kid(P, x, P->stack[k]);
        }
        P->nstack = i - 1;
        push(P, x);
        return 0;
    }
    case 'p': return sw_wrap(P, NK_EXIST_METATYPE, 0, 0);
    case 'M': return sw_wrap(P, NK_METATYPE, next(P), 0); /* with representation: T thick, t thin, o objc */
    case 'm': return sw_wrap(P, NK_EXIST_METATYPE, next(P), 0);
    case 'l': case 'c': {
        struct node *ex = mk(P, NK_EXIST);
        ex->a = 1;
        if (c == 'c') {
            struct node *sup = pop_type(P);
            if (!sup) return fail(P, "bad superclass constraint");
            ex->b = 1;
            add_kid(P, ex, sup);
        }
        if (protocol_list(P, ex)) return -1;
        push(P, ex);
        return 0;
    }
    case 'B': case 'L': return function(P, FN_BLOCK);
    case 'E': return function(P, FN_NOESCAPE);
    case 'C': return function(P, FN_C);
    case 'f': return function(P, FN_THIN);
    case 'A': return function(P, FN_AUTOCLOSURE);
    case 'K': return function(P, FN_AUTOCLOSURE_NOESCAPE);
    case 'w': case 'o': case 'u': return sw_wrap(P, NK_STORAGE, c, 0);
    case 'S': {
        int s = next(P);
        if (s == 'p') return 0; /* parenthesised type: a no-op */
        struct node *n = mk(P, NK_BOUND), *base = mk(P, NK_STD), *l = mk(P, NK_LIST);
        if (s == 'q' || s == 'a') {
            struct node *t = pop_type(P);
            if (!t) return fail(P, "bad sugared type");
            base->sub = s;
            add_kid(P, l, t);
        } else if (s == 'D') {
            struct node *v = pop_type(P), *k = pop_type(P);
            if (!k || !v) return fail(P, "bad sugared dictionary");
            base->sub = 'D';
            add_kid(P, l, k);
            add_kid(P, l, v);
        } else {
            return fail(P, "unknown sugared type");
        }
        add_kid(P, n, base);
        add_kid(P, n, l);
        push(P, n);
        return 0;
    }
    default:
        return fail(P, "unsupported special type");
    }
}

static int annotation(struct parser *P) {
    int c = next(P);
    switch (c) {
    case 'a': return flag(P, FL_ASYNC, 0);
    case 'b': return flag(P, FL_SENDABLE, 0);
    case 'c': return flag(P, FL_GLOBAL_ACTOR, 1);
    case 'K': return flag(P, FL_TYPED_THROWS, 1);
    case 'T': case 'A': return flag(P, FL_OTHER, 0); /* sending result, @isolated(any) */
    case 'i': return sw_wrap(P, NK_PARAMFLAG, 'i', 0x400);
    case 'u': return sw_wrap(P, NK_PARAMFLAG, 'u', 0x800);
    default: return fail(P, "unsupported annotation");
    }
}

/* ---- protocol conformances ------------------------------------------------
 * Bound generic arguments of opaque types may carry the conformances they
 * were checked with (retroactive conformances, "g"). Types are resolved
 * here by looking conformances up at run time, so these are parsed and
 * dropped. */
static int pop_conformance_list(struct parser *P) {
    if (pop_kind(P, NK_EMPTY)) return 0;
    for (;;) {
        struct node *n = pop(P);
        if (!n) return fail(P, "bad conformance list");
        if (n->kind == NK_FIRST) return pop(P) ? 0 : fail(P, "bad conformance list");
    }
}
static int conformance(struct parser *P) {
    int h = next(P);
    switch (h) {
    case 'P': case 'p': case 'r': /* protocol-conformance-ref in the type's module / the protocol's / resilient */
        if (!pop(P)) return fail(P, "bad conformance reference");
        push(P, mk(P, NK_CONFREF));
        return 0;
    case 'C': { /* type protocol-conformance-ref conformance-list 'HC' */
        if (pop_conformance_list(P)) return -1;
        if (!pop_kind(P, NK_CONFREF)) {
            /* protocol module */
            if (!pop(P) || !pop(P)) return fail(P, "bad concrete conformance");
        }
        if (!pop(P)) return fail(P, "bad concrete conformance");
        push(P, mk(P, NK_CONF));
        return 0;
    }
    case 'D': case 'I': case 'A': case 'O': { /* dependent, inherited, associated, opaque */
        if (h != 'O' && mindex(P) < 0) return fail(P, "bad dependent conformance");
        int pops = h == 'A' ? 3 : 2;
        for (int i = 0; i < pops; i++)
            if (!pop(P)) return fail(P, "bad dependent conformance");
        push(P, mk(P, NK_CONF));
        return 0;
    }
    default:
        return fail(P, "unsupported conformance mangling");
    }
}
static int retroactive_conformance(struct parser *P) {
    if (mindex(P) < 0 || !pop_kind(P, NK_CONF)) return fail(P, "bad retroactive conformance");
    return 0;
}

static int op(struct parser *P) {
    int c = next(P);
    if (c >= 0x01 && c <= 0x17) return symbolic(P, c);
    if (c >= 0x18 && c <= 0x1f) return fail(P, "absolute symbolic references are not supported");
    if (is_digit(c)) {
        P->p--;
        return identifier(P);
    }
    switch (c) {
    case 'A': return multi_subst(P);
    case 'B': return builtin(P);
    case 'H': return conformance(P);
    case 'g': return retroactive_conformance(P);
    case 'C': case 'O': case 'V': case 'P': case 'a': return nominal(P, c);
    case 'E': return extension(P);
    case 'G': return bound_generic(P);
    case 'K': return flag(P, FL_THROWS, 0);
    case 'L': {
        /* name discriminator 'LL': a private declaration */
        if (!next_if(P, 'L')) return fail(P, "local declarations are not supported");
        struct node *disc = pop_kind(P, NK_IDENT), *name = pop_kind(P, NK_IDENT);
        if (!disc || !name) return fail(P, "bad private declaration name");
        struct node *n = mk(P, NK_PRIVATE);
        n->text = name->text;
        add_kid(P, n, disc);
        push(P, n);
        return 0;
    }
    case 'Q': return archetype(P);
    case 'S': return std_subst(P);
    case 'X': return special(P);
    case 'Y': return annotation(P);
    case 'c': return function(P, FN_SWIFT);
    case 'd': push(P, mk(P, NK_VARIADIC)); return 0;
    case 'h': return sw_wrap(P, NK_PARAMFLAG, 'h', 2);
    case 'n': return sw_wrap(P, NK_PARAMFLAG, 'n', 3);
    case 'z': return sw_wrap(P, NK_PARAMFLAG, 'z', 1);
    case 'm': return sw_wrap(P, NK_METATYPE, 0, 0);
    case 'p': {
        struct node *ex = mk(P, NK_EXIST);
        if (protocol_list(P, ex)) return -1;
        push(P, ex);
        return 0;
    }
    case 'q': {
        struct node *g = gparam_index(P);
        if (!g) return fail(P, "bad generic parameter index");
        push(P, g);
        return 0;
    }
    case 's': {
        struct node *m = mk(P, NK_MODULE);
        m->text = "Swift";
        push(P, m);
        return 0;
    }
    case 't': return tuple(P);
    case 'x': push(P, gparam(P, 0, 0)); return 0;
    case 'y': push(P, mk(P, NK_EMPTY)); return 0;
    case '_': push(P, mk(P, NK_FIRST)); return 0;
    default: {
        static __thread char why[48];
        snprintf(why, sizeof why, "unsupported mangling operator '%c'", c > 0x20 && c < 0x7f ? c : '?');
        return fail(P, why);
    }
    }
}

/* Parses a whole mangled type name. `$s`/`$S`/`_T0` prefixes (protocol
 * names in requirement signatures carry one) and a leading 0xFF (marks
 * names relative to a protocol, see protocols.c) are skipped. */
struct node *sw_parse(struct parser *P, struct arena *ar, const char *name, size_t len) {
    memset(P, 0, sizeof *P);
    P->ar = ar;
    P->p = name;
    P->end = name + len;
    if (P->p < P->end && (unsigned char)*P->p == 0xFF) P->p++;
    if (P->end - P->p >= 2 && P->p[0] == '$' && (P->p[1] == 's' || P->p[1] == 'S')) P->p += 2;
    else if (P->end - P->p >= 3 && !memcmp(P->p, "_T0", 3)) P->p += 3;
    while (P->p < P->end)
        if (op(P)) return NULL;
    if (P->nstack != 1) {
        fail(P, P->nstack ? "trailing operands" : "empty name");
        return NULL;
    }
    return P->stack[0];
}

size_t sw_mangled_name_length(const char *name) {
    const unsigned char *p = (const unsigned char *)name;
    while (*p) {
        if (*p >= 0x01 && *p <= 0x17) p += 5;
        else if (*p >= 0x18 && *p <= 0x1f) p += 9;
        else p++;
    }
    return p - (const unsigned char *)name;
}
