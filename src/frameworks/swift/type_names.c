/* Names of types for people: printing the tree demangle.c builds, and
 * metadata (swift_getTypeName, swift_demangle). */
#define _GNU_SOURCE
#include <pthread.h>
#include <stdarg.h>
#include <string.h>

#include "demangle.h"

void sw_sb_putn(struct sbuf *b, const char *s, size_t n) {
    if (b->n + n + 1 > b->cap) {
        b->cap = (b->n + n + 1) * 2;
        b->s = realloc(b->s, b->cap);
    }
    memcpy(b->s + b->n, s, n);
    b->n += n;
    b->s[b->n] = 0;
}
void sw_sb_puts(struct sbuf *b, const char *s) { sw_sb_putn(b, s, strlen(s)); }
static void sb_printf(struct sbuf *b, const char *fmt, ...) __attribute__((format(printf, 2, 3)));
static void sb_printf(struct sbuf *b, const char *fmt, ...) {
    char tmp[256];
    va_list ap;
    va_start(ap, fmt);
    int n = vsnprintf(tmp, sizeof tmp, fmt, ap);
    va_end(ap);
    if (n > 0) sw_sb_putn(b, tmp, (size_t)n < sizeof tmp ? (size_t)n : sizeof tmp - 1);
}
char *sw_sb_take(struct sbuf *b) {
    if (!b->s) sw_sb_putn(b, "", 0);
    return b->s;
}

/* ---- context descriptors ------------------------------------------------------- */
const sw_context_descriptor *sw_ctx_parent(const sw_context_descriptor *c) {
    return sw_rel_indirect(&c->parent);
}
static const char *ctx_name(const sw_context_descriptor *c) {
    switch (sw_ctx_kind(c->flags)) {
    case SW_CTX_MODULE: return sw_rel((const int32_t *)c + 2);
    case SW_CTX_PROTOCOL: return sw_rel(&((const sw_protocol_descriptor *)c)->name);
    case SW_CTX_CLASS: case SW_CTX_STRUCT: case SW_CTX_ENUM:
        return sw_rel(&((const sw_type_context_descriptor *)c)->name);
    default: return NULL;
    }
}

/* "(extension in Module):", as Swift marks what an extension declared: only
 * a constrained one, or one in another module than its type's, has a
 * context of its own. */
static void print_extension_mark(struct sbuf *b, const sw_context_descriptor *c) {
    while (c && sw_ctx_kind(c->flags) != SW_CTX_MODULE) c = sw_ctx_parent(c);
    if (c) sb_printf(b, "(extension in %s):", ctx_name(c));
}

/* "Module.Outer.Name". Extensions print as the type they extend; anonymous
 * contexts (private and local declarations) are left out. */
void sw_print_ctx(struct sbuf *b, const sw_context_descriptor *c) {
    if (!c) return;
    unsigned k = sw_ctx_kind(c->flags);
    if (k == SW_CTX_ANONYMOUS) {
        sw_print_ctx(b, sw_ctx_parent(c));
        return;
    }
    if (k == SW_CTX_EXTENSION) {
        const int32_t *ext = (const int32_t *)c + 2;
        const char *m = sw_rel(ext);
        struct arena ar = {0};
        struct parser P;
        struct node *n = m ? sw_parse(&P, &ar, m, sw_mangled_name_length(m)) : NULL;
        if (n && n->kind == NK_BOUND) n = n->kids[0];
        if (!b->key) print_extension_mark(b, sw_ctx_parent(c));
        if (n) sw_print_node(b, n);
        else sw_print_ctx(b, sw_ctx_parent(c));
        sw_arena_free(&ar);
        return;
    }
    if (k == SW_CTX_OPAQUE_TYPE) {
        sw_sb_puts(b, "<opaque type>");
        return;
    }
    const sw_context_descriptor *parent = sw_ctx_parent(c);
    if (k != SW_CTX_MODULE && parent) {
        size_t before = b->n;
        sw_print_ctx(b, parent);
        if (b->n != before) sw_sb_puts(b, ".");
    }
    const char *name = ctx_name(c);
    sw_sb_puts(b, name ? name : "?");
}

void sw_context_name(const sw_context_descriptor *c, char *buf, size_t len) {
    struct sbuf b = {.key = 1};
    sw_print_ctx(&b, c);
    snprintf(buf, len, "%s", sw_sb_take(&b));
    free(b.s);
}

/* ---- printing ------------------------------------------------------------------- */
static void print_gparam(struct sbuf *b, unsigned depth, unsigned index) {
    char tmp[16];
    int n = 0;
    do {
        tmp[n++] = 'A' + index % 26;
        index /= 26;
    } while (index && n < 8);
    while (n) sw_sb_putn(b, &tmp[--n], 1);
    if (depth) sb_printf(b, "%u", depth);
}
static const char *builtin_name(const char *t, char *buf, size_t len) {
    static const struct { char c; const char *name; } names[] = {
        {'b', "BridgeObject"}, {'B', "UnsafeValueBuffer"}, {'c', "RawUnsafeContinuation"},
        {'D', "DefaultActorStorage"}, {'d', "NonDefaultDistributedActorStorage"}, {'e', "Executor"},
        {'I', "IntLiteral"}, {'j', "Job"}, {'o', "NativeObject"}, {'O', "UnknownObject"},
        {'p', "RawPointer"}, {'t', "SILToken"}, {'w', "Word"}, {0, 0}};
    if (t[0] == 'i' || t[0] == 'f') {
        snprintf(buf, len, "%s%.*s", t[0] == 'i' ? "Int" : "FPIEEE", (int)strlen(t + 1) - 1, t + 1);
        return buf;
    }
    for (int i = 0; names[i].c; i++)
        if (names[i].c == t[0]) return names[i].name;
    return "?";
}
static void print_list(struct sbuf *b, struct node *const *k, unsigned n, const char *sep) {
    for (unsigned i = 0; i < n; i++) {
        if (i) sw_sb_puts(b, sep);
        sw_print_node(b, k[i]);
    }
}
static void print_objc_proto(struct sbuf *b, const void *p) {
    RT(const char *(*)(const void *), getname, "_protocol_getName");
    sw_sb_puts(b, "__C.");
    sw_sb_puts(b, p && getname ? getname(p) : "?");
}

/* A nominal type with one argument list per level: each list belongs to
 * the matching enclosing type, as in Outer<A>.Inner<B>. */
static void print_bound(struct sbuf *b, const struct node *nom, struct node *const *lev, unsigned nlev) {
    const struct node *own = lev[nlev - 1];
    if (nom->kind == NK_STD && !nom->a && nlev == 1 &&
        ((nom->sub == 'a' && own->nkids == 1) || (nom->sub == 'D' && own->nkids == 2))) {
        sw_sb_puts(b, "[");
        print_list(b, own->kids, own->nkids, " : ");
        sw_sb_puts(b, "]");
        return;
    }
    if (nlev > 1 && nom->kind == NK_NOMINAL &&
        (nom->kids[0]->kind == NK_NOMINAL || nom->kids[0]->kind == NK_CTX || nom->kids[0]->kind == NK_STD)) {
        print_bound(b, nom->kids[0], lev, nlev - 1);
        sw_sb_puts(b, ".");
        sw_print_node(b, nom->kids[1]);
    } else {
        sw_print_node(b, nom);
        if (nlev > 1) {
            /* Enclosing levels we cannot attribute: print them all here. */
            unsigned printed = 0;
            for (unsigned i = 0; i < nlev; i++)
                for (unsigned j = 0; j < lev[i]->nkids; j++) {
                    sw_sb_puts(b, printed++ ? ", " : "<");
                    sw_print_node(b, lev[i]->kids[j]);
                }
            if (printed) sw_sb_puts(b, ">");
            return;
        }
    }
    if (own->nkids) {
        sw_sb_puts(b, "<");
        sw_print_node(b, own);
        sw_sb_puts(b, ">");
    }
}

void sw_print_node(struct sbuf *b, const struct node *n) {
    switch (n->kind) {
    case NK_IDENT: case NK_MODULE: sw_sb_puts(b, n->text); break;
    case NK_PRIVATE:
        if (b->key) sw_sb_puts(b, n->text);
        else sb_printf(b, "(%s in %s)", n->text, n->kids[0]->text);
        break;
    case NK_LIST: print_list(b, n->kids, n->nkids, ", "); break;
    case NK_EXT:
        if (!b->key) sb_printf(b, "(extension in %s):", n->kids[0]->text);
        sw_print_node(b, n->kids[1]);
        break;
    case NK_NOMINAL:
        sw_print_node(b, n->kids[0]);
        sw_sb_puts(b, ".");
        sw_print_node(b, n->kids[1]);
        break;
    case NK_CTX: sw_print_ctx(b, n->ptr); break;
    case NK_OBJC_PROTO: print_objc_proto(b, n->ptr); break;
    case NK_ACCESSOR: sw_sb_puts(b, "<accessor>"); break;
    case NK_XEXIST: case NK_XSHAPE: sw_sb_puts(b, "<extended existential>"); break;
    case NK_STD: sw_sb_puts(b, "Swift."); sw_sb_puts(b, sw_std_lookup(n)->name); break;
    case NK_BOUND: {
        const struct node *base = n->kids[0], *l = n->kids[n->nkids - 1];
        if (base->kind == NK_STD && !base->a && base->sub == 'q' && n->nkids == 2 && l->nkids == 1) {
            const struct node *t = l->kids[0];
            int paren = t->kind == NK_FUNC || (t->kind == NK_EXIST && t->nkids + (t->a && !t->b) > 1);
            if (paren) sw_sb_puts(b, "(");
            sw_print_node(b, t);
            sw_sb_puts(b, paren ? ")?" : "?");
        } else {
            print_bound(b, base, n->kids + 1, n->nkids - 1);
        }
        break;
    }
    case NK_PACK:
        sw_sb_puts(b, "Pack{");
        for (unsigned i = 0; i < n->nkids; i++) {
            if (i) sw_sb_puts(b, ", ");
            sw_print_node(b, n->kids[i]);
        }
        sw_sb_puts(b, "}");
        break;
    case NK_TUPLE:
        sw_sb_puts(b, "(");
        for (unsigned i = 0; i < n->nkids; i++) {
            const struct node *e = n->kids[i];
            if (i) sw_sb_puts(b, ", ");
            if (e->text) sb_printf(b, "%s: ", e->text);
            sw_print_node(b, e->kids[0]);
            if (e->a) sw_sb_puts(b, "...");
        }
        sw_sb_puts(b, ")");
        break;
    case NK_FUNC: {
        static const char *const conv[] = {[FN_BLOCK] = "@convention(block) ", [FN_C] = "@convention(c) ",
                                           [FN_THIN] = "@convention(thin) ", [FN_AUTOCLOSURE] = "@autoclosure ",
                                           [FN_AUTOCLOSURE_NOESCAPE] = "@autoclosure "};
        for (unsigned i = 2; i < n->nkids; i++)
            if (n->kids[i]->a == FL_GLOBAL_ACTOR) {
                sw_sb_puts(b, "@");
                sw_print_node(b, n->kids[i]->kids[0]);
                sw_sb_puts(b, " ");
            }
        if ((unsigned)n->sub < sizeof conv / sizeof *conv && conv[(int)n->sub]) sw_sb_puts(b, conv[(int)n->sub]);
        if (n->a & FL_SENDABLE) sw_sb_puts(b, "@Sendable ");
        const struct node *params = n->kids[1];
        if (params->kind == NK_TUPLE) sw_print_node(b, params);
        else {
            sw_sb_puts(b, "(");
            sw_print_node(b, params);
            sw_sb_puts(b, ")");
        }
        if (n->a & FL_ASYNC) sw_sb_puts(b, " async");
        if (n->a & FL_THROWS) sw_sb_puts(b, " throws");
        for (unsigned i = 2; i < n->nkids; i++)
            if (n->kids[i]->a == FL_TYPED_THROWS) {
                sw_sb_puts(b, " throws(");
                sw_print_node(b, n->kids[i]->kids[0]);
                sw_sb_puts(b, ")");
            }
        sw_sb_puts(b, " -> ");
        sw_print_node(b, n->kids[0]);
        break;
    }
    case NK_PARAMFLAG:
        sw_sb_puts(b, n->sub == 'z' ? "inout " : n->sub == 'h' ? "__shared " : n->sub == 'n' ? "__owned "
                   : n->sub == 'i' ? "isolated " : "sending ");
        sw_print_node(b, n->kids[0]);
        break;
    case NK_METATYPE: case NK_EXIST_METATYPE: {
        const struct node *t = n->kids[0];
        if (n->sub) sw_sb_puts(b, n->sub == 'T' ? "@thick " : n->sub == 't' ? "@thin " : "@objc_metatype ");
        int paren = t->kind == NK_FUNC;
        if (paren) sw_sb_puts(b, "(");
        sw_print_node(b, t);
        sw_sb_puts(b, paren ? ").Type" : ".Type");
        break;
    }
    case NK_EXIST: {
        unsigned first = n->b ? 1 : 0, count = 0;
        if (n->b) {
            sw_print_node(b, n->kids[0]);
            count++;
        }
        for (unsigned i = first; i < n->nkids; i++, count++) {
            if (count) sw_sb_puts(b, " & ");
            sw_print_node(b, n->kids[i]);
        }
        if (n->a && !n->b) {
            if (count) sw_sb_puts(b, " & ");
            sw_sb_puts(b, "Swift.AnyObject");
            count++;
        }
        if (!count) sw_sb_puts(b, "Any");
        break;
    }
    case NK_GPARAM: print_gparam(b, n->a, n->b); break;
    case NK_DEPMEMBER:
        sw_print_node(b, n->kids[0]);
        sw_sb_puts(b, ".");
        sw_print_node(b, n->kids[1]);
        break;
    case NK_BUILTIN: {
        char tmp[32];
        sw_sb_puts(b, "Builtin.");
        sw_sb_puts(b, builtin_name(n->text, tmp, sizeof tmp));
        break;
    }
    case NK_OPAQUE:
        sb_printf(b, "<opaque type #%u of ", n->a);
        sw_print_ctx(b, sw_ctx_parent(n->kids[0]->ptr));
        sw_sb_puts(b, ">");
        break;
    case NK_STORAGE:
        sw_sb_puts(b, n->sub == 'w' ? "weak " : n->sub == 'o' ? "unowned " : "unowned(unsafe) ");
        sw_print_node(b, n->kids[0]);
        break;
    default: sw_sb_puts(b, "?"); break;
    }
}

/* ---- type names --------------------------------------------------------------------------- */
static void print_metadata(struct sbuf *b, const sw_metadata *m, int qualified);

static void print_desc_name(struct sbuf *b, const sw_context_descriptor *d, int qualified) {
    if (qualified) sw_print_ctx(b, d);
    else {
        const char *n = ctx_name(d);
        sw_sb_puts(b, n ? n : "?");
    }
}
static void print_proto_ref(struct sbuf *b, proto_ref p, int qualified) {
    if (p < 4096 || p >= (1ULL << 47)) {
        dx_log(1, "swift: bad protocol reference %#lx in an existential", (unsigned long)p);
        sw_sb_puts(b, "<bad protocol>");
        return;
    }
    if (p & PROTO_OBJC) {
        RT(const char *(*)(const void *), getname, "_protocol_getName");
        const void *proto = (const void *)(p & ~(proto_ref)1);
        const char *n = getname ? getname(proto) : NULL;
        /* a protocol_t the runtime has not registered: its name is the
         * field after isa */
        if (!n) n = ((const char *const *)proto)[1];
        /* One declared in Swift: _TtP, then the module and the name, each
         * after its length, and an underscore. */
        char *module, *name, *end;
        size_t m = n && !strncmp(n, "_TtP", 4) ? strtoul(n + 4, &module, 10) : 0;
        size_t k = m && m < strlen(module) ? strtoul(module + m, &name, 10) : 0;
        if (k && k < strlen(name) && !strcmp(end = name + k, "_")) {
            if (qualified) sb_printf(b, "%.*s.", (int)m, module);
            sb_printf(b, "%.*s", (int)k, name);
            return;
        }
        sw_sb_puts(b, n ? n : "?");
    } else {
        print_desc_name(b, (const sw_context_descriptor *)p, qualified);
    }
}
/* Generic parameters of a context that are its parents' (the rest are its
 * own). The anonymous context around a private declaration carries that
 * declaration's own generic signature, so it is skipped: counted, it would
 * make a private generic type's parameters look inherited (and its
 * arguments go unprinted: Priv<A> and Priv<B> both named "Priv"). */
static unsigned inherited_params(const sw_context_descriptor *c) {
    for (const sw_context_descriptor *p = sw_ctx_parent(c); p; p = sw_ctx_parent(p)) {
        if (sw_ctx_kind(p->flags) == SW_CTX_ANONYMOUS) continue;
        const sw_generic_context_header *h = sw_generic_header(p);
        if (h) return h->num_params;
    }
    return 0;
}
static void print_metadata(struct sbuf *b, const sw_metadata *m, int qualified);
/* "Outer<A>.Inner<B>": each enclosing type with the arguments of its own
 * generic parameters, taken from the innermost type's key arguments.
 * Unqualified names are just the innermost type with its arguments. */
static void print_generic_ctx(struct sbuf *b, const sw_context_descriptor *c, const void *const *args,
                              int qualified, int innermost) {
    unsigned k = sw_ctx_kind(c->flags);
    const sw_context_descriptor *parent = sw_ctx_parent(c);
    if (k == SW_CTX_ANONYMOUS) {
        if (parent) print_generic_ctx(b, parent, args, qualified, 0);
        return;
    }
    if (k == SW_CTX_MODULE) {
        if (qualified) sw_sb_puts(b, ctx_name(c));
        return;
    }
    if (k == SW_CTX_EXTENSION) {
        sw_print_ctx(b, c); /* the extended type */
    } else {
        if (qualified && parent) {
            size_t before = b->n;
            print_generic_ctx(b, parent, args, qualified, 0);
            if (b->n != before) sw_sb_puts(b, ".");
        }
        const char *name = ctx_name(c);
        sw_sb_puts(b, name ? name : "?");
    }
    const sw_generic_context_header *h = sw_generic_header(c);
    if (!h || !args || (!qualified && !innermost)) return;
    const uint8_t *params = (const uint8_t *)(h + 1);
    unsigned npacks, nshapes;
    sw_pack_shapes(h, &npacks, &nshapes);
    unsigned from = inherited_params(c), key = nshapes, printed = 0;
    for (unsigned i = 0; i < h->num_params; i++) {
        if (!(params[i] & SW_GP_HAS_KEY_ARGUMENT)) continue;
        if (i >= from) {
            sw_sb_puts(b, printed++ ? ", " : "<");
            if ((params[i] & SW_GP_KIND_MASK) == 1) {
                /* A pack: its elements, as Swift prints them. */
                const void *const *pack = (const void *const *)args[key];
                size_t n = sw_pack_count(pack);
                const void *const *elems = sw_pack_elements(pack);
                sw_sb_puts(b, "Pack{");
                for (size_t j = 0; j < n; j++) {
                    if (j) sw_sb_puts(b, ", ");
                    print_metadata(b, elems[j], qualified);
                }
                sw_sb_puts(b, "}");
            } else {
                print_metadata(b, args[key], qualified);
            }
        }
        key++;
    }
    if (printed) sw_sb_puts(b, ">");
}

static const char *const builtin_syms[] = {"i1_", "i8_", "i16_", "i32_", "i64_", "i128_", "i256_", "i512_",
                                           "f16_", "f32_", "f64_", "f80_", "f128_", "o", "O", "b", "p", "w",
                                           "B", "D", "c", "e", "j", "I", NULL};

static void print_metadata(struct sbuf *b, const sw_metadata *m, int qualified) {
    if (!m) {
        sw_sb_puts(b, "<null>");
        return;
    }
    switch (sw_kind(m)) {
    case SW_KIND_CLASS: {
        const sw_class_metadata *c = (const sw_class_metadata *)m;
        if (!sw_class_is_swift(c)) {
            RT(const char *(*)(const void *), cname, "_class_getName");
            sw_sb_puts(b, cname ? cname(c) : "?");
            return;
        }
    } /* fall through */
    case SW_KIND_STRUCT: case SW_KIND_ENUM: case SW_KIND_OPTIONAL: case SW_KIND_FOREIGN_CLASS:
    case SW_KIND_FOREIGN_REFERENCE_TYPE: {
        const sw_type_context_descriptor *d = sw_type_descriptor(m);
        if (!d) {
            sw_sb_puts(b, "<unknown type>");
            return;
        }
        print_generic_ctx(b, (const sw_context_descriptor *)d, sw_generic_args(m), qualified, 1);
        return;
    }
    case SW_KIND_OBJC_CLASS_WRAPPER: {
        RT(const char *(*)(const void *), cname, "_class_getName");
        sw_sb_puts(b, cname ? cname(((const sw_objc_wrapper_metadata *)m)->cls) : "?");
        return;
    }
    case SW_KIND_TUPLE: {
        const sw_tuple_metadata *t = (const sw_tuple_metadata *)m;
        const char *labels = t->labels;
        sw_sb_puts(b, "(");
        for (size_t i = 0; i < t->num_elements; i++) {
            if (i) sw_sb_puts(b, ", ");
            if (labels) {
                const char *sp = strchr(labels, ' ');
                if (sp && sp != labels) {
                    sw_sb_putn(b, labels, sp - labels);
                    sw_sb_puts(b, ": ");
                }
                labels = sp ? sp + 1 : NULL;
            }
            print_metadata(b, t->elements[i].type, qualified);
        }
        sw_sb_puts(b, ")");
        return;
    }
    case SW_KIND_FUNCTION: {
        const sw_function_metadata *f = (const sw_function_metadata *)m;
        unsigned np = f->flags & SW_FN_NUM_PARAMS_MASK;
        unsigned conv = (f->flags & SW_FN_CONVENTION_MASK) >> SW_FN_CONVENTION_SHIFT;
        const uint32_t *pf = (f->flags & SW_FN_PARAM_FLAGS) ? (const uint32_t *)(f->params + np) : NULL;
        if (f->flags & SW_FN_SENDABLE) sw_sb_puts(b, "@Sendable ");
        if (conv == 1) sw_sb_puts(b, "@convention(block) ");
        else if (conv == 2) sw_sb_puts(b, "@convention(thin) ");
        else if (conv == 3) sw_sb_puts(b, "@convention(c) ");
        sw_sb_puts(b, "(");
        for (unsigned i = 0; i < np; i++) {
            if (i) sw_sb_puts(b, ", ");
            if (pf && (pf[i] & 0x7F) == 1) sw_sb_puts(b, "inout ");
            print_metadata(b, f->params[i], qualified);
            if (pf && (pf[i] & 0x80)) sw_sb_puts(b, "...");
        }
        sw_sb_puts(b, ")");
        if (f->flags & SW_FN_ASYNC) sw_sb_puts(b, " async");
        if (f->flags & SW_FN_THROWS) sw_sb_puts(b, " throws");
        sw_sb_puts(b, " -> ");
        print_metadata(b, f->result, qualified);
        return;
    }
    case SW_KIND_EXISTENTIAL: {
        const sw_existential_metadata *e = (const sw_existential_metadata *)m;
        const void *const *tail = (const void *const *)(e + 1);
        if (dx_verbose && e->num_protocols > 64)
            dx_log(1, "swift: existential %p has %u protocols (flags %#x)", (const void *)m, e->num_protocols, e->flags);
        int has_super = (e->flags & 0x40000000) != 0;
        int class_bound = !(e->flags & 0x80000000);
        unsigned count = 0;
        if (has_super) {
            print_metadata(b, tail[0], qualified);
            count++;
        }
        const proto_ref *ps = (const proto_ref *)(tail + has_super);

        for (uint32_t i = 0; i < e->num_protocols; i++, count++) {
            if (count) sw_sb_puts(b, " & ");
            print_proto_ref(b, ps[i], qualified);
        }
        if (class_bound && !has_super && !e->num_protocols) {
            sw_sb_puts(b, qualified ? "Swift.AnyObject" : "AnyObject");
            count++;
        }
        if (!count) sw_sb_puts(b, "Any");
        return;
    }
    case SW_KIND_METATYPE: case SW_KIND_EXISTENTIAL_METATYPE: {
        const sw_metadata *inst = ((const sw_metatype_metadata *)m)->instance_type;
        int paren = inst && sw_kind(inst) == SW_KIND_FUNCTION;
        if (paren) sw_sb_puts(b, "(");
        print_metadata(b, inst, qualified);
        sw_sb_puts(b, paren ? ").Type" : ".Type");
        return;
    }
    case SW_KIND_OPAQUE: {
        char sym[32], tmp[32];
        for (int i = 0; builtin_syms[i]; i++) {
            snprintf(sym, sizeof sym, "_$sB%sN", builtin_syms[i]);
            const char *full = sw_rt(sym);
            if (full && full + sizeof(void *) == (const char *)m) {
                sw_sb_puts(b, "Builtin.");
                sw_sb_puts(b, builtin_name(builtin_syms[i], tmp, sizeof tmp));
                return;
            }
        }
        sw_sb_puts(b, "<builtin type>");
        return;
    }
    default:
        sb_printf(b, "<metadata kind 0x%lx>", (unsigned long)sw_kind(m));
    }
}

static pthread_mutex_t names_lock = PTHREAD_MUTEX_INITIALIZER;
static struct sw_map names;

const char *sw_type_name(const sw_metadata *m, int qualified) {
    pthread_mutex_lock(&names_lock);
    const char *s = sw_map_get(&names, (uintptr_t)m, qualified != 0, NULL);
    pthread_mutex_unlock(&names_lock);
    if (s) return s;
    struct sbuf b = {0};
    print_metadata(&b, m, qualified);
    char *name = sw_sb_take(&b);
    pthread_mutex_lock(&names_lock);
    const char *again = sw_map_get(&names, (uintptr_t)m, qualified != 0, NULL);
    if (again) {
        free(name);
        s = again;
    } else {
        sw_map_put(&names, (uintptr_t)m, qualified != 0, name);
        s = name;
    }
    pthread_mutex_unlock(&names_lock);
    return s;
}

/* TypeNamePair swift_getTypeName(const Metadata *, bool qualified):
 * {data, length}, returned in rax:rdx. The string lives forever. */
struct type_name_pair {
    const char *data;
    uintptr_t length;
};
static struct type_name_pair d_swift_getTypeName(const sw_metadata *m, _Bool qualified) {
    const char *s = sw_type_name(m, qualified);
    return (struct type_name_pair){s, strlen(s)};
}
DX_FN(swift_getTypeName);

/* char *swift_demangle(mangled, length, outputBuffer, outputBufferSize,
 * flags): the public demangling entry point. This runtime only knows the
 * type grammar, so it demangles type manglings ($s...D, $s...N metadata,
 * $s...Mn descriptors) and returns NULL for anything else. */
static char *d_swift_demangle(const char *mangled, size_t len, char *out, size_t *outsize, uint32_t flags) {
    if (!mangled || flags) return NULL;
    if (len >= 2 && mangled[0] == '_' && mangled[1] == '$') {
        mangled++;
        len--;
    }
    /* A protocol descriptor symbol names the protocol without its 'P'. */
    static const struct { const char *suffix, *prefix, *append; } kinds[] = {
        {"Mn", "nominal type descriptor for ", ""}, {"Mp", "protocol descriptor for ", "P"},
        {"Mp", "protocol descriptor for ", ""}, {"MD", "demangling cache variable for type metadata for ", ""},
        {"Ma", "type metadata accessor for ", ""}, {"N", "type metadata for ", ""}, {"D", "", ""}, {0, 0, 0}};
    for (int k = 0; kinds[k].suffix; k++) {
        size_t sl = strlen(kinds[k].suffix);
        if (len <= sl + 2 || memcmp(mangled + len - sl, kinds[k].suffix, sl)) continue;
        struct arena ar = {0};
        struct parser P;
        size_t al = strlen(kinds[k].append);
        char *text = sw_arena_alloc(&ar, len - sl + al + 1);
        memcpy(text, mangled, len - sl);
        memcpy(text + len - sl, kinds[k].append, al);
        const struct node *n = sw_parse(&P, &ar, text, len - sl + al);
        if (!n) {
            sw_arena_free(&ar);
            continue;
        }
        struct sbuf b = {0};
        sw_sb_puts(&b, kinds[k].prefix);
        sw_print_node(&b, n);
        sw_arena_free(&ar);
        if (out && outsize) {
            if (b.n + 1 > *outsize) {
                free(b.s);
                return NULL;
            }
            memcpy(out, b.s, b.n + 1);
            *outsize = b.n;
            free(b.s);
            return out;
        }
        return b.s; /* the program's free() is the host's */
    }
    return NULL;
}
DX_FN(swift_demangle);
