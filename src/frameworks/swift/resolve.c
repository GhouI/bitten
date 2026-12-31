/* Mangled type names -> metadata: generic environments, finding types and
 * protocols by name, and turning the tree demangle.c builds into metadata. */
#define _GNU_SOURCE
#include <pthread.h>
#include <string.h>

#include "demangle.h"

/* ---- runtime entry points reached through the registry -------------------
 * Public Swift and Objective-C runtime functions implemented elsewhere in
 * bitten are looked up by their exported names, so this file does not
 * depend on how (or whether yet) they are implemented. Loaded images come
 * first, as with dyld: a Mach-O image may define standard-library types
 * itself (tests compiled as the module Swift do). */
/* Demangling looks the same few names up again and again (standard types
 * such as Optional, tried as "_$sSqN" and then "_$sSqMn"), and each lookup
 * walks every image's export trie, so the answers are kept. A name that
 * wasn't found is looked up again once another image has loaded. */
#define RT_CACHE 1024
static struct rt_entry {
    char *name;
    void *value;
    uint32_t images; /* image count when it was looked up (for misses) */
} rt_cache[RT_CACHE];
static pthread_mutex_t rt_lock = PTHREAD_MUTEX_INITIALIZER;
void *sw_rt(const char *name) {
    uint32_t h = 2166136261u;
    for (const char *c = name; *c; c++) h = (h ^ (unsigned char)*c) * 16777619u;
    uint32_t images = dx_image_count();
    pthread_mutex_lock(&rt_lock);
    for (unsigned i = 0; i < RT_CACHE; i++) {
        struct rt_entry *e = &rt_cache[(h + i) % RT_CACHE];
        if (!e->name) break;
        if (!strcmp(e->name, name)) {
            if (e->value || e->images == images) {
                void *v = e->value;
                pthread_mutex_unlock(&rt_lock);
                return v;
            }
            break;
        }
    }
    pthread_mutex_unlock(&rt_lock);
    void *v = dx_global_lookup(name);
    pthread_mutex_lock(&rt_lock);
    for (unsigned i = 0; i < RT_CACHE / 2; i++) {
        struct rt_entry *e = &rt_cache[(h + i) % RT_CACHE];
        if (e->name && strcmp(e->name, name)) continue;
        if (!e->name) e->name = strdup(name);
        e->value = v;
        e->images = images;
        break;
    }
    pthread_mutex_unlock(&rt_lock);
    return v;
}

/* ---- generic signatures and environments ----------------------------------------- */
const sw_generic_context_header *sw_generic_header(const sw_context_descriptor *c) {
    if (!c || !sw_ctx_is_generic(c->flags)) return NULL;
    const char *p = (const char *)c;
    switch (sw_ctx_kind(c->flags)) {
    case SW_CTX_CLASS: return (const void *)(p + sizeof(sw_class_descriptor) + 8);
    case SW_CTX_STRUCT: return (const void *)(p + sizeof(sw_struct_descriptor) + 8);
    case SW_CTX_ENUM: return (const void *)(p + sizeof(sw_enum_descriptor) + 8);
    case SW_CTX_EXTENSION: return (const void *)(p + 12);
    case SW_CTX_ANONYMOUS: case SW_CTX_OPAQUE_TYPE: return (const void *)(p + 8);
    default: return NULL;
    }
}
static const sw_generic_requirement *header_reqs(const sw_generic_context_header *h) {
    const uint8_t *params = (const uint8_t *)(h + 1);
    return (const void *)(params + ((h->num_params + 3) & ~3u));
}

void sw_env_init(struct sw_env *e, const sw_context_descriptor *ctx, const void *const *args) {
    memset(e, 0, sizeof *e);
    e->ctx = ctx;
    e->args = args;
    /* Cumulative parameter counts of the enclosing generic contexts,
     * outermost first: generic parameters are numbered by depth (how many
     * generic contexts out) and index within that depth. */
    unsigned counts[32], n = 0;
    for (const sw_context_descriptor *c = ctx; c && n < 32; c = sw_ctx_parent(c)) {
        const sw_generic_context_header *h = sw_generic_header(c);
        if (h) counts[n++] = h->num_params;
    }
    for (unsigned i = n; i-- > 0;)
        if (!e->nlevels || counts[i] > e->levels[e->nlevels - 1])
            if (e->nlevels < sizeof e->levels / sizeof *e->levels) e->levels[e->nlevels++] = counts[i];
    const sw_generic_context_header *h = sw_generic_header(ctx);
    if (h) {
        e->nparams = h->num_params;
        e->params = (const uint8_t *)(h + 1);
        e->nreqs = h->num_requirements;
        e->reqs = header_reqs(h);
        unsigned npacks;
        sw_pack_shapes(h, &npacks, &e->nshapes);
    }
}

/* Flat parameter position of (depth, index), or -1. */
static long param_position(const struct sw_env *e, unsigned depth, unsigned index) {
    if (!e->nlevels) return depth == 0 ? (long)index : -1;
    if (depth >= e->nlevels) return -1;
    unsigned base = depth ? e->levels[depth - 1] : 0;
    if (base + index >= e->levels[depth]) return -1;
    return base + index;
}
static unsigned key_param_count(const struct sw_env *e) {
    unsigned k = 0;
    for (unsigned i = 0; i < e->nparams; i++)
        if (e->params[i] & SW_GP_HAS_KEY_ARGUMENT) k++;
    return k;
}

static const sw_metadata *env_param(const struct sw_env *e, unsigned depth, unsigned index) {
    if (e->self && depth == 0 && index == 0) return e->self;
    long pos = param_position(e, depth, index);
    if (pos < 0) return NULL;
    if (e->flat) return e->flat[pos];
    if (!e->args) return NULL;
    if (!e->params) return e->args[pos];
    if ((unsigned)pos >= e->nparams || !(e->params[pos] & SW_GP_HAS_KEY_ARGUMENT)) return NULL;
    /* Pack lengths come first; a pack parameter's argument is its (heap,
     * tagged) pack, which callers that take packs unwrap. */
    unsigned k = e->nshapes;
    for (long i = 0; i < pos; i++)
        if (e->params[i] & SW_GP_HAS_KEY_ARGUMENT) k++;
    return e->args[k];
}

/* ---- protocols -------------------------------------------------------------------- */

const sw_protocol_requirement *sw_protocol_requirements(const sw_protocol_descriptor *p) {
    const sw_generic_requirement *sig = (const void *)(p + 1);
    return (const void *)(sig + p->num_requirements_in_signature);
}

/* The requirement of protocol `p` for associated type `name`: associated
 * type names are listed in requirement order. */
const sw_protocol_requirement *sw_assoc_type_requirement(const sw_protocol_descriptor *p,
                                                         const char *name) {
    const char *names = sw_rel(&p->associated_type_names);
    if (!names) return NULL;
    size_t len = strlen(name);
    unsigned which = 0;
    const char *s = names;
    for (;;) {
        const char *sp = strchr(s, ' ');
        size_t n = sp ? (size_t)(sp - s) : strlen(s);
        if (n == len && !memcmp(s, name, n)) break;
        if (!sp) return NULL;
        s = sp + 1;
        which++;
    }
    const sw_protocol_requirement *r = sw_protocol_requirements(p);
    for (uint32_t i = 0; i < p->num_requirements; i++)
        if ((r[i].flags & 0xF) == 7 && which-- == 0) return &r[i];
    return NULL;
}

/* ---- name -> descriptor index ------------------------------------------------------ */
/* Types and protocols named in the mangling (rather than by symbolic
 * reference) are found by their qualified name in every image's
 * __swift5_types and __swift5_protos, indexed once and kept current as
 * images load. */
static pthread_mutex_t index_lock = PTHREAD_MUTEX_INITIALIZER;
static struct sw_map name_index; /* (hash, kind) -> struct named* */
static int index_ready;
struct named {
    struct named *next;
    char *name;
    const sw_context_descriptor *desc;
};

static void index_add(const sw_context_descriptor *d) {
    if (!d) return;
    struct sbuf b = {.key = 1};
    sw_print_ctx(&b, d);
    char *name = sw_sb_take(&b);
    unsigned k = sw_ctx_kind(d->flags);
    uintptr_t h = sw_hash_bytes(name, strlen(name));
    struct named *n = malloc(sizeof *n);
    n->name = name;
    n->desc = d;
    n->next = sw_map_get(&name_index, h, k, NULL);
    sw_map_put(&name_index, h, k, n);
}
static void index_types(const struct sw_section *s, void *ctx) {
    const int32_t *e = s->start;
    for (size_t i = 0; i < s->size / 4; i++) {
        int32_t off = e[i] & ~3;
        if (!off) continue;
        const void *p = (const char *)&e[i] + off;
        /* low bits: 0 direct descriptor, 1 indirect */
        if ((e[i] & 3) == 1) p = *(const void *const *)p;
        else if ((e[i] & 3) != 0) continue;
        pthread_mutex_lock(&index_lock);
        index_add(p);
        pthread_mutex_unlock(&index_lock);
    }
}
static void index_protos(const struct sw_section *s, void *ctx) {
    const int32_t *e = s->start;
    for (size_t i = 0; i < s->size / 4; i++) {
        const void *p = sw_rel_indirect(&e[i]);
        pthread_mutex_lock(&index_lock);
        index_add(p);
        pthread_mutex_unlock(&index_lock);
    }
}
static const sw_context_descriptor *find_by_name(const char *name, unsigned kind) {
    pthread_mutex_lock(&index_lock);
    int ready = index_ready;
    index_ready = 1;
    pthread_mutex_unlock(&index_lock);
    if (!ready) {
        sw_each_section(SW_SECT_TYPES, index_types, NULL, 1);
        sw_each_section(SW_SECT_TYPES2, index_types, NULL, 1);
        sw_each_section(SW_SECT_PROTOS, index_protos, NULL, 1);
    }
    pthread_mutex_lock(&index_lock);
    const sw_context_descriptor *r = NULL;
    for (struct named *n = sw_map_get(&name_index, sw_hash_bytes(name, strlen(name)), kind, NULL); n;
         n = n->next)
        if (!strcmp(n->name, name)) {
            r = n->desc;
            break;
        }
    pthread_mutex_unlock(&index_lock);
    return r;
}

/* ---- resolution ------------------------------------------------------------------------ */
struct resolver {
    const struct sw_env *env;
    const char *why;
    const struct node *what;
};
static const sw_metadata *resolve(struct resolver *R, const struct node *n);
static const sw_metadata *rfail(struct resolver *R, const struct node *n, const char *why) {
    if (!R->why) {
        R->why = why;
        R->what = n;
    }
    return NULL;
}

static int is_class_metadata(const sw_metadata *m) {
    uintptr_t k = sw_kind(m);
    if (k == SW_KIND_CLASS || k == SW_KIND_OBJC_CLASS_WRAPPER || k == SW_KIND_FOREIGN_CLASS) return 1;
    if (k == SW_KIND_EXISTENTIAL) {
        const sw_existential_metadata *e = (const sw_existential_metadata *)m;
        return !(e->flags & 0x80000000u);
    }
    return 0;
}
/* The class object (Swift metadata or Objective-C class) behind class-like metadata. */
const void *sw_class_of_metadata(const sw_metadata *m) {
    if (sw_kind(m) == SW_KIND_OBJC_CLASS_WRAPPER) return ((const sw_objc_wrapper_metadata *)m)->cls;
    if (sw_kind(m) == SW_KIND_CLASS) return m;
    return NULL;
}
int sw_is_subclass(const sw_metadata *sub, const sw_metadata *sup) {
    const void *s = sw_class_of_metadata(sub), *t = sw_class_of_metadata(sup);
    if (!s || !t) return sub == sup;
    for (const sw_class_metadata *c = s; c; c = c->superclass)
        if ((const void *)c == t) return 1;
    return 0;
}

/* Checks generic requirements against an environment. Witness tables of
 * the key protocol requirements are appended to key_out (if given). */
int sw_check_requirements(const sw_generic_requirement *reqs, unsigned n, const struct sw_env *e,
                          const void **key_out, unsigned *nkey) {
    for (unsigned i = 0; i < n; i++) {
        const sw_generic_requirement *r = &reqs[i];
        unsigned kind = r->flags & 0x1F;
        if (r->flags & 0x40) continue; /* value generics: not supported, assume satisfied */
        if (r->flags & 0x20) {
            /* A pack requirement: each element of the pack conforms; the
             * key argument is the pack of their witness tables. Other pack
             * requirements (same type, layout) are assumed satisfied. */
            if (kind != SW_REQ_PROTOCOL) continue;
            const char *pname = sw_rel(&r->param);
            const void *const *pack =
                pname ? (const void *const *)sw_type_in_env(pname, sw_mangled_name_length(pname), e) : NULL;
            if (!pack || !((uintptr_t)pack & 1)) return -1;
            int32_t off = r->content;
            const char *p = (const char *)&r->content + (off & ~3);
            if (off & 1) p = *(const char *const *)p;
            if (off & 2) return -1; /* Objective-C protocols over packs: not supported */
            size_t count = sw_pack_count(pack);
            const void *const *elems = sw_pack_elements(pack);
            const void **wts = alloca((count + 1) * sizeof *wts);
            for (size_t j = 0; j < count; j++) {
                wts[j] = sw_conforms_to(elems[j], (const sw_protocol_descriptor *)p);
                if (!wts[j]) return -1;
            }
            if ((r->flags & SW_GP_HAS_KEY_ARGUMENT) && key_out) key_out[(*nkey)++] = sw_heap_pack(wts, count);
            continue;
        }
        if (kind == SW_REQ_SAME_CONFORMANCE || kind == SW_REQ_SAME_SHAPE || kind == SW_REQ_INVERTED_PROTOCOLS)
            continue;
        const char *pname = sw_rel(&r->param);
        const sw_metadata *subject = pname ? sw_type_in_env(pname, sw_mangled_name_length(pname), e) : NULL;
        if (!subject) return -1;
        switch (kind) {
        case SW_REQ_PROTOCOL: {
            int32_t off = r->content;
            const char *p = (const char *)&r->content + (off & ~3);
            if (off & 1) p = *(const char *const *)p;
            if (off & 2) {
                /* Objective-C protocol: only classes can conform. */
                RT(int (*)(const void *, const void *), conforms, "_class_conformsToProtocol");
                const void *cls = sw_class_of_metadata(subject);
                if (!cls || !conforms || !conforms(cls, p)) return -1;
                break;
            }
            const sw_witness_table *wt = sw_conforms_to(subject, (const sw_protocol_descriptor *)p);
            if (!wt) return -1;
            if ((r->flags & SW_GP_HAS_KEY_ARGUMENT) && key_out) key_out[(*nkey)++] = wt;
            break;
        }
        case SW_REQ_SAME_TYPE: {
            const char *other = sw_rel(&r->content);
            const sw_metadata *o = other ? sw_type_in_env(other, sw_mangled_name_length(other), e) : NULL;
            if (o != subject) return -1;
            break;
        }
        case SW_REQ_BASE_CLASS: {
            const char *other = sw_rel(&r->content);
            const sw_metadata *o = other ? sw_type_in_env(other, sw_mangled_name_length(other), e) : NULL;
            if (!o || !sw_is_subclass(subject, o)) return -1;
            break;
        }
        case SW_REQ_LAYOUT:
            if (r->content == 0 && !is_class_metadata(subject)) return -1; /* 0: class layout */
            break;
        }
    }
    return 0;
}

/* Metadata of a nominal type descriptor applied to its generic arguments
 * (flat: every parameter of every level, outermost first). */
static const sw_metadata *instantiate(struct resolver *R, const struct node *at,
                                      const sw_type_context_descriptor *d, const sw_metadata *const *flat,
                                      unsigned nflat) {
    const void *access = sw_rel(&d->access_function);
    const sw_generic_context_header *h = sw_generic_header((const sw_context_descriptor *)d);
    if (!h) {
        if (nflat) return rfail(R, at, "generic arguments for a non-generic type");
        if (!access) return rfail(R, at, "type has no metadata accessor");
        /* A non-generic type's accessor takes just the request. */
        return ((sw_response(*)(sw_request))access)(0).value;
    }
    if (nflat != h->num_params) return rfail(R, at, "wrong number of generic arguments");
    struct sw_env e;
    sw_env_init(&e, (const sw_context_descriptor *)d, NULL);
    e.flat = flat;
    const void **key = alloca((h->num_key_arguments + 1) * sizeof *key);
    unsigned npacks, nshapes;
    const sw_pack_shape_descriptor *pd = sw_pack_shapes(h, &npacks, &nshapes);
    unsigned nk = nshapes;
    for (unsigned i = 0; i < h->num_params; i++)
        if (e.params[i] & SW_GP_HAS_KEY_ARGUMENT) key[nk++] = flat[i];
    /* Each shape class's length, from a metadata pack of that class. */
    for (unsigned i = 0; i < npacks; i++)
        if (pd[i].kind == 0 && pd[i].index < nk && pd[i].shape_class < nshapes)
            key[pd[i].shape_class] = (const void *)(uintptr_t)sw_pack_count((const void *const *)key[pd[i].index]);
    if (sw_check_requirements(e.reqs, e.nreqs, &e, key, &nk))
        return rfail(R, at, "generic arguments do not satisfy the type's requirements");
    if (nk != h->num_key_arguments) return rfail(R, at, "unsupported generic signature");
    const sw_metadata *m = sw_get_generic_metadata(d, key);
    return m ? m : rfail(R, at, "generic metadata could not be instantiated");
}

static const sw_type_context_descriptor *nominal_descriptor(struct resolver *R, const struct node *n,
                                                            const sw_metadata **direct) {
    *direct = NULL;
    if (n->kind == NK_CTX) return n->ptr;
    struct sbuf b = {.key = 1};
    char sym[64];
    if (n->kind == NK_STD) {
        const struct stdtype *s = sw_std_lookup(n);
        snprintf(sym, sizeof sym, "_$sS%s%cN", n->a ? "c" : "", n->sub);
        *direct = sw_rt(sym);
        if (*direct) return NULL;
        snprintf(sym, sizeof sym, "_$sS%s%cMn", n->a ? "c" : "", n->sub);
        const void *d = sw_rt(sym);
        if (!d) rfail(R, n, s->kind == 'P' ? "standard library protocol not available"
                                           : "standard library type not available");
        return d;
    }
    if (n->kind != NK_NOMINAL) return rfail(R, n, "not a nominal type"), NULL;
    const struct node *ctx = n->kids[0];
    if (ctx->kind == NK_MODULE && !strcmp(ctx->text, "__C") && n->sub == 'C') {
        /* An Objective-C class, by name. */
        RT(const void *(*)(const char *), getclass, "_objc_getClass");
        RT(const sw_metadata *(*)(const void *), sw_wrap, "_swift_getObjCClassMetadata");
        const void *cls = getclass ? getclass(n->kids[1]->text) : NULL;
        if (!cls) return rfail(R, n, "no such Objective-C class"), NULL;
        *direct = sw_wrap ? sw_wrap(cls) : cls;
        return NULL;
    }
    sw_print_node(&b, n);
    unsigned kind = n->sub == 'C' ? SW_CTX_CLASS : n->sub == 'O' ? SW_CTX_ENUM : SW_CTX_STRUCT;
    const sw_context_descriptor *d = find_by_name(sw_sb_take(&b), kind);
    free(b.s);
    if (!d) rfail(R, n, n->sub == 'a' ? "type aliases are not supported" : "no type with this name is loaded");
    return (const sw_type_context_descriptor *)d;
}

static proto_ref resolve_proto(struct resolver *R, const struct node *n) {
    switch (n->kind) {
    case NK_CTX: return (proto_ref)n->ptr;
    case NK_OBJC_PROTO: return (proto_ref)n->ptr | PROTO_OBJC;
    case NK_STD: {
        char sym[64];
        snprintf(sym, sizeof sym, "_$sS%s%cMp", n->a ? "c" : "", n->sub);
        const void *p = sw_rt(sym);
        if (!p) rfail(R, n, "standard library protocol not available");
        return (proto_ref)p;
    }
    case NK_NOMINAL: {
        if (n->kids[0]->kind == NK_MODULE && !strcmp(n->kids[0]->text, "__C")) {
            RT(const void *(*)(const char *), getproto, "_objc_getProtocol");
            const void *p = getproto ? getproto(n->kids[1]->text) : NULL;
            if (!p) rfail(R, n, "no such Objective-C protocol");
            return p ? (proto_ref)p | PROTO_OBJC : 0;
        }
        struct sbuf b = {.key = 1};
        sw_print_node(&b, n);
        const void *p = find_by_name(sw_sb_take(&b), SW_CTX_PROTOCOL);
        free(b.s);
        if (!p && n->kids[0]->kind == NK_MODULE) {
            /* One declared @objc in Swift has no Swift descriptor, only an
             * Objective-C protocol under the old mangling of its name. */
            RT(const void *(*)(const char *), getproto, "_objc_getProtocol");
            const char *module = n->kids[0]->text, *name = n->kids[1]->text;
            char old[512];
            if (snprintf(old, sizeof old, "_TtP%zu%s%zu%s_", strlen(module), module, strlen(name), name) < (int)sizeof old)
                p = getproto ? getproto(old) : NULL;
            if (p) return (proto_ref)p | PROTO_OBJC;
        }
        if (!p) rfail(R, n, "no protocol with this name is loaded");
        return (proto_ref)p;
    }
    default: rfail(R, n, "not a protocol"); return 0;
    }
}

/* Witness table for `type` (the value of generic parameter `base`, when it
 * is one) conforming to `proto`: from the environment's own requirements if
 * it has them (they are what the caller passed), else by lookup. */
static const sw_witness_table *env_conformance(const struct sw_env *e, const struct node *base,
                                               const sw_metadata *type, const sw_protocol_descriptor *proto) {
    if (e->self_wt && base->kind == NK_GPARAM && base->a == 0 && base->b == 0 &&
        sw_rel_indirect(&e->self_wt->description->protocol) == proto)
        return e->self_wt;
    if (base->kind == NK_GPARAM && e->args && e->reqs) {
        unsigned k = key_param_count(e);
        for (unsigned i = 0; i < e->nreqs; i++) {
            const sw_generic_requirement *r = &e->reqs[i];
            if ((r->flags & 0x1F) != SW_REQ_PROTOCOL || !(r->flags & SW_GP_HAS_KEY_ARGUMENT)) continue;
            const void *p = (const char *)&r->content + (r->content & ~3);
            if (r->content & 1) p = *(const void *const *)p;
            const char *pn = sw_rel(&r->param);
            if (p == proto && pn && pn[0] == 'x' && pn[1] == 0 && base->a == 0 && base->b == 0) return e->args[k];
            if (p == proto && pn) {
                struct arena ar = {0};
                struct parser P;
                const struct node *g = sw_parse(&P, &ar, pn, sw_mangled_name_length(pn));
                int same = g && g->kind == NK_GPARAM && g->a == base->a && g->b == base->b;
                sw_arena_free(&ar);
                if (same) return e->args[k];
            }
            k++;
        }
    }
    return sw_conforms_to(type, proto);
}

static const sw_metadata *resolve_depmember(struct resolver *R, const struct node *n) {
    const struct node *base = n->kids[0];
    const sw_metadata *bt = resolve(R, base);
    if (!bt) return NULL;
    const char *name = n->kids[1]->text;
    const sw_protocol_descriptor *proto = NULL;
    if (n->nkids > 2) {
        proto_ref p = resolve_proto(R, n->kids[2]);
        if (!p || (p & PROTO_OBJC)) return rfail(R, n, "bad protocol for an associated type");
        proto = (const sw_protocol_descriptor *)p;
    } else if (R->env->reqs) {
        /* No protocol written: the base's requirements say which one has an
         * associated type of this name. */
        for (unsigned i = 0; i < R->env->nreqs && !proto; i++) {
            const sw_generic_requirement *r = &R->env->reqs[i];
            if ((r->flags & 0x1F) != SW_REQ_PROTOCOL || (r->content & 2)) continue;
            const void *p = (const char *)&r->content + (r->content & ~3);
            if (r->content & 1) p = *(const void *const *)p;
            if (sw_assoc_type_requirement(p, name)) proto = p;
        }
    }
    if (!proto) return rfail(R, n, "cannot tell which protocol declares this associated type");
    const sw_protocol_requirement *req = sw_assoc_type_requirement(proto, name);
    if (!req) return rfail(R, n, "protocol has no associated type with this name");
    const sw_witness_table *wt = env_conformance(R->env, base, bt, proto);
    if (!wt) return rfail(R, n, "base type does not conform to the protocol");
    const sw_metadata *m = sw_get_assoc_type_witness(wt, bt, sw_protocol_requirements(proto) - 1, req);
    if (!m) return rfail(R, n, "associated type witness could not be resolved");
    return m;
}

static const sw_metadata *resolve_tuple(struct resolver *R, const struct node *n) {
    if (n->nkids == 1 && !n->kids[0]->text) return resolve(R, n->kids[0]->kids[0]);
    const sw_metadata **el = alloca((n->nkids + 1) * sizeof *el);
    struct sbuf labels = {0};
    int any_label = 0;
    for (unsigned i = 0; i < n->nkids; i++) {
        if (!(el[i] = resolve(R, n->kids[i]->kids[0]))) return NULL;
        if (n->kids[i]->text) {
            sw_sb_puts(&labels, n->kids[i]->text);
            any_label = 1;
        }
        sw_sb_puts(&labels, " ");
    }
    /* The labels string is kept: tuple metadata refers to it forever. */
    const sw_metadata *m = sw_get_tuple_metadata(n->nkids, el, any_label ? sw_sb_take(&labels) : NULL);
    if (!any_label) free(labels.s);
    return m;
}

static const sw_metadata *resolve_function(struct resolver *R, const struct node *n) {
    RT(const sw_metadata *(*)(uintptr_t, const sw_metadata *const *, const uint32_t *, const sw_metadata *),
       getfn, "_swift_getFunctionTypeMetadata");
    RT(const sw_metadata *(*)(uintptr_t, uintptr_t, const sw_metadata *const *, const uint32_t *,
                              const sw_metadata *, const sw_metadata *),
       getfn_actor, "_swift_getFunctionTypeMetadataGlobalActor");
    const sw_metadata *result = resolve(R, n->kids[0]);
    if (!result) return NULL;
    const struct node *params = n->kids[1];
    const struct node *const *ps = &params;
    unsigned np = 1;
    if (params->kind == NK_TUPLE) {
        ps = (const struct node *const *)params->kids;
        np = params->nkids;
    }
    const sw_metadata **pm = alloca((np + 1) * sizeof *pm);
    uint32_t *pf = alloca((np + 1) * sizeof *pf);
    int any_flags = 0;
    for (unsigned i = 0; i < np; i++) {
        const struct node *p = ps[i];
        pf[i] = 0;
        if (p->kind == NK_ELEM) {
            if (p->a) pf[i] |= 0x80; /* variadic */
            p = p->kids[0];
        }
        while (p->kind == NK_PARAMFLAG) {
            pf[i] |= p->a;
            p = p->kids[0];
        }
        if (pf[i]) any_flags = 1;
        if (!(pm[i] = resolve(R, p))) return NULL;
    }
    uintptr_t flags = np;
    switch (n->sub) {
    case FN_BLOCK: flags |= 1u << SW_FN_CONVENTION_SHIFT; break;
    case FN_THIN: flags |= 2u << SW_FN_CONVENTION_SHIFT; break;
    case FN_C: flags |= 3u << SW_FN_CONVENTION_SHIFT; break;
    }
    if (n->sub == FN_SWIFT || n->sub == FN_AUTOCLOSURE || n->sub == FN_BLOCK) flags |= SW_FN_ESCAPING;
    if (n->a & FL_THROWS) flags |= SW_FN_THROWS;
    if (n->a & FL_ASYNC) flags |= SW_FN_ASYNC;
    if (n->a & FL_SENDABLE) flags |= SW_FN_SENDABLE;
    if (any_flags) flags |= SW_FN_PARAM_FLAGS;
    if (n->a & FL_TYPED_THROWS) return rfail(R, n, "typed throws function types are not supported yet");
    if (n->a & FL_GLOBAL_ACTOR) {
        const sw_metadata *actor = NULL;
        for (unsigned i = 2; i < n->nkids; i++)
            if (n->kids[i]->a == FL_GLOBAL_ACTOR && !(actor = resolve(R, n->kids[i]->kids[0]))) return NULL;
        if (!getfn_actor) return rfail(R, n, "function type metadata is not available yet");
        return getfn_actor(flags | SW_FN_GLOBAL_ACTOR, 0, pm, any_flags ? pf : NULL, result, actor);
    }
    if (!getfn) return rfail(R, n, "function type metadata is not available yet");
    return getfn(flags, pm, any_flags ? pf : NULL, result);
}

static const sw_metadata *resolve_existential(struct resolver *R, const struct node *n) {
    RT(const sw_metadata *(*)(uintptr_t, const sw_metadata *, size_t, const proto_ref *), getex,
       "_swift_getExistentialTypeMetadata");
    const sw_metadata *super = NULL;
    unsigned first = n->b ? 1 : 0, np = n->nkids - first;
    int class_bound = n->a;
    if (n->b && !(super = resolve(R, n->kids[0]))) return NULL;
    proto_ref *ps = alloca((np + 1) * sizeof *ps);
    for (unsigned i = 0; i < np; i++) {
        if (!(ps[i] = resolve_proto(R, n->kids[first + i]))) return NULL;
        if (ps[i] & PROTO_OBJC) class_bound = 1;
        /* Protocol flags bit 16: set when any type may conform; clear when
         * the protocol is class-bound. */
        else if (!(((const sw_protocol_descriptor *)ps[i])->flags & 0x10000)) class_bound = 1;
    }
    if (!getex) return rfail(R, n, "existential metadata is not available yet");
    /* ProtocolClassConstraint: 0 = class, 1 = any. */
    return getex(class_bound ? 0 : 1, super, np, ps);
}

static const sw_metadata *resolve_opaque(struct resolver *R, const struct node *n);

static const sw_metadata *resolve(struct resolver *R, const struct node *n) {
    switch (n->kind) {
    case NK_CTX: case NK_NOMINAL: case NK_STD: {
        const sw_metadata *direct;
        const sw_type_context_descriptor *d = nominal_descriptor(R, n, &direct);
        if (direct) return direct;
        return d ? instantiate(R, n, d, NULL, 0) : NULL;
    }
    case NK_BOUND: {
        const sw_metadata *direct;
        const sw_type_context_descriptor *d = nominal_descriptor(R, n->kids[0], &direct);
        if (!d) return direct ? rfail(R, n, "generic arguments for a non-generic type") : NULL;
        unsigned na = 0;
        for (unsigned i = 1; i < n->nkids; i++) na += n->kids[i]->nkids;
        const sw_metadata **args = alloca((na + 1) * sizeof *args);
        na = 0;
        for (unsigned i = 1; i < n->nkids; i++)
            for (unsigned j = 0; j < n->kids[i]->nkids; j++)
                if (!(args[na++] = resolve(R, n->kids[i]->kids[j]))) return NULL;
        return instantiate(R, n, d, args, na);
    }
    case NK_ACCESSOR:
        /* An accessor function stands for types the mangling cannot name
         * (e.g. ones involving local declarations); it takes the context's
         * generic arguments. */
    {
        const void *const *args = R->env->args;
        if (!args && R->env->flat) {
            /* Arguments given flat (an opaque type's underlying type): lay
             * them out the way accessors take them, key arguments then
             * witness tables. */
            const struct sw_env *e = R->env;
            const void **key = alloca((e->nparams + e->nreqs + 1) * sizeof *key);
            unsigned nk = 0;
            for (unsigned i = 0; i < e->nparams && e->flat[i]; i++)
                if (e->params[i] & SW_GP_HAS_KEY_ARGUMENT) key[nk++] = e->flat[i];
            /* The opaque result types' own requirements come last and have
             * no values here; the accessor takes only the outer ones. */
            int quiet = dx_verbose;
            dx_verbose = 0;
            for (unsigned i = 0; i < e->nreqs; i++)
                if (sw_check_requirements(e->reqs + i, 1, (struct sw_env *)e, key, &nk)) break;
            dx_verbose = quiet;
            args = key;
        }
        return ((const sw_metadata *(*)(const void *const *))n->ptr)(args);
    }
    case NK_TUPLE: return resolve_tuple(R, n);
    case NK_PACK: {
        const void **el = alloca((n->nkids + 1) * sizeof *el);
        for (unsigned i = 0; i < n->nkids; i++)
            if (!(el[i] = resolve(R, n->kids[i]))) return NULL;
        return (const sw_metadata *)sw_heap_pack(el, n->nkids);
    }
    case NK_FUNC: return resolve_function(R, n);
    case NK_PARAMFLAG: case NK_STORAGE: return resolve(R, n->kids[0]);
    case NK_METATYPE: {
        const sw_metadata *t = resolve(R, n->kids[0]);
        if (!t) return NULL;
        return sw_get_metatype_metadata(t);
    }
    case NK_EXIST_METATYPE: {
        RT(const sw_metadata *(*)(const sw_metadata *), getexm, "_swift_getExistentialMetatypeMetadata");
        const sw_metadata *t = resolve(R, n->kids[0]);
        if (!t) return NULL;
        if (sw_kind(t) != SW_KIND_EXISTENTIAL && sw_kind(t) != SW_KIND_EXISTENTIAL_METATYPE) {
            /* `T.Type` written with Xp for a concrete type is a plain metatype. */
            return sw_get_metatype_metadata(t);
        }
        if (!getexm) return rfail(R, n, "existential metatype metadata is not available yet");
        return getexm(t);
    }
    case NK_EXIST: return resolve_existential(R, n);
    case NK_XEXIST: {
        const void **args = alloca((n->nkids + 1) * sizeof *args);
        for (unsigned i = 0; i < n->nkids; i++)
            if (!(args[i] = resolve(R, n->kids[i]))) return NULL;
        const sw_metadata *m = sw_get_extended_existential(n->ptr, args, n->nkids);
        return m ? m : rfail(R, n, "extended existential metadata could not be made");
    }
    case NK_GPARAM: {
        const sw_metadata *m = env_param(R->env, n->a, n->b);
        return m ? m : rfail(R, n, "generic parameter has no value in this context");
    }
    case NK_DEPMEMBER: return resolve_depmember(R, n);
    case NK_BUILTIN: {
        char sym[48];
        snprintf(sym, sizeof sym, "_$sB%sN", n->text);
        /* $sB...N names the full metadata {value witnesses, kind}; the
         * metadata itself (address point) is the word after it, which is
         * also how compiled code refers to it. */
        const char *full = sw_rt(sym);
        return full ? (const sw_metadata *)(full + sizeof(void *))
                    : rfail(R, n, "builtin type metadata is not available");
    }
    case NK_OPAQUE: return resolve_opaque(R, n);
    default: return rfail(R, n, "not a type");
    }
}

/* Underlying type #index of an opaque type descriptor ("some P"), resolved
 * in the environment of the opaque type's generic signature. */
static const char *opaque_underlying(const sw_context_descriptor *d, unsigned index) {
    const char *missing = dx_stub_name(d);
    if (missing) dx_fatal("swift: opaque result type %s is not implemented in bitten yet", missing);
    unsigned count = sw_ctx_kind_flags(d->flags);
    if (index >= count) return NULL;
    const sw_generic_context_header *h = sw_generic_header(d);
    const int32_t *names = h ? (const int32_t *)(header_reqs(h) + h->num_requirements)
                             : (const int32_t *)((const char *)d + 8);
    return sw_rel(&names[index]);
}

static const sw_metadata *resolve_opaque(struct resolver *R, const struct node *n) {
    const sw_context_descriptor *d = n->kids[0]->ptr;
    const char *name = opaque_underlying(d, n->a);
    if (!name) return rfail(R, n, "opaque type has no such underlying type");
    unsigned na = n->nkids - 1;
    struct sw_env e;
    sw_env_init(&e, d, NULL);
    /* The descriptor's signature ends with a level of its own for the
     * opaque result types; names give arguments for the outer levels only. */
    unsigned outer = e.nlevels >= 2 ? e.levels[e.nlevels - 2] : 0;
    if (na != e.nparams && na != outer) {
        dx_log(1, "swift: opaque type has %u params (%u outer), given %u", e.nparams, outer, na);
        return rfail(R, n, "wrong number of arguments for an opaque type");
    }
    const sw_metadata **args = alloca((e.nparams + 1) * sizeof *args);
    for (unsigned i = 0; i <= e.nparams; i++) args[i] = NULL;
    for (unsigned i = 0; i < na; i++)
        if (!(args[i] = resolve(R, n->kids[i + 1]))) return NULL;
    e.flat = args;
    const sw_metadata *m = sw_type_in_env(name, sw_mangled_name_length(name), &e);
    return m ? m : rfail(R, n, "underlying type of an opaque type could not be resolved");
}

static void report(const char *name, size_t len, const struct node *root, struct resolver *R,
                   const char *parse_err) {
    if (!dx_verbose) return;
    struct sbuf b = {0};
    if (root) sw_print_node(&b, root);
    else {
        /* Show the raw name with symbolic references elided, or (with
         * BITTEN_DEMANGLE_DUMP) replaced by the mangling of what they name,
         * which swift-demangle can then read. */
        int dump = getenv("BITTEN_DEMANGLE_DUMP") != NULL;
        if (dump) sw_sb_puts(&b, "$s");
        for (size_t i = 0; i < len; i++) {
            unsigned char c = name[i];
            if (c >= 1 && c <= 0x17) {
                const char *sym = NULL;
                if (dump && i + 5 <= len) {
                    int32_t off;
                    memcpy(&off, name + i + 1, 4);
                    const void *t = name + i + 1 + off;
                    if (c == 0x02 || c == 0x0c) t = *(const void *const *)t;
                    uintptr_t at = 0;
                    sym = dx_symbol_for_address(t, &at);
                    if (sym && at != (uintptr_t)t) sym = NULL;
                }
                if (sym) {
                    size_t n = strlen(sym);
                    if (!strncmp(sym, "_$s", 3)) sym += 3, n -= 3;
                    if (n >= 2 && (!strcmp(sym + n - 2, "Mn") || !strcmp(sym + n - 2, "MQ") || !strcmp(sym + n - 2, "Mp")))
                        n -= 2;
                    sw_sb_putn(&b, sym, n);
                } else {
                    sw_sb_puts(&b, "<ref>");
                }
                i += 4;
            } else if (c >= 0x20 && c < 0x7f) sw_sb_putn(&b, (const char *)&c, 1);
        }
    }
    struct sbuf w = {0};
    if (R && R->what && R->what != root) sw_print_node(&w, R->what);
    dx_log(1, "swift: cannot resolve type %s: %s%s%s%s", sw_sb_take(&b), parse_err ? parse_err : R->why,
           w.s ? " (" : "", w.s ? w.s : "", w.s ? ")" : "");
    free(b.s);
    free(w.s);
}

const sw_metadata *sw_type_in_env(const char *name, size_t len, const struct sw_env *e) {
    struct arena ar = {0};
    struct parser P;
    const struct node *n = sw_parse(&P, &ar, name, len);
    const sw_metadata *m = NULL;
    struct resolver R = {.env = e};
    if (!n) report(name, len, NULL, NULL, P.err);
    else if (!(m = resolve(&R, n))) report(name, len, n, &R, NULL);
    sw_arena_free(&ar);
    return m;
}

const sw_metadata *sw_type_by_mangled_name(const char *name, size_t len, const sw_context_descriptor *ctx,
                                           const void *const *args) {
    struct sw_env e;
    sw_env_init(&e, ctx, args);
    return sw_type_in_env(name, len, &e);
}

/* ---- metadata helpers ----------------------------------------------------------------- */
const sw_type_context_descriptor *sw_type_descriptor(const sw_metadata *m) {
    if (!m) return NULL;
    switch (sw_kind(m)) {
    case SW_KIND_STRUCT: case SW_KIND_ENUM: case SW_KIND_OPTIONAL: case SW_KIND_FOREIGN_CLASS:
    case SW_KIND_FOREIGN_REFERENCE_TYPE:
        return ((const sw_value_metadata *)m)->description;
    case SW_KIND_CLASS: {
        const sw_class_metadata *c = (const sw_class_metadata *)m;
        return sw_class_is_swift(c) ? (const sw_type_context_descriptor *)c->description : NULL;
    }
    default: return NULL;
    }
}

const void *const *sw_generic_args(const sw_metadata *m) {
    const sw_type_context_descriptor *d = sw_type_descriptor(m);
    if (!d || !sw_ctx_is_generic(d->flags)) return NULL;
    if (sw_kind(m) != SW_KIND_CLASS) return (const void *const *)m + 2;
    const sw_class_descriptor *cd = (const sw_class_descriptor *)d;
    if (sw_ctx_kind_flags(d->flags) & SW_CLASS_HAS_RESILIENT_SUPERCLASS) {
        /* The bounds are computed when the class's metadata is first set up. */
        const intptr_t *bounds = sw_rel((const int32_t *)&cd->metadata_negative_size_in_words);
        if (!bounds || !bounds[0]) return NULL;
        return (const void *const *)((const char *)m + bounds[0]);
    }
    return (const void *const *)m + (cd->metadata_positive_size_in_words - cd->num_immediate_members);
}

/* ---- exported entry points ---------------------------------------------------------------- */
/* All of these are SWIFT_CC(swift) without self/error/context registers,
 * which on x86-64 is the C convention. The metadata request state is
 * ignored: everything this runtime hands out is complete. */
static const sw_metadata *d_swift_getTypeByMangledNameInContext(const char *name, size_t len,
                                                                const sw_context_descriptor *ctx,
                                                                const void *const *args) {
    return sw_type_by_mangled_name(name, len, ctx, args);
}
DX_FN(swift_getTypeByMangledNameInContext);
/* The "2" entry points differ only in that they may return noncopyable
 * types; this runtime does not tell those apart. */
DX_EXPORT("_swift_getTypeByMangledNameInContext2", d_swift_getTypeByMangledNameInContext);

static const sw_metadata *d_swift_getTypeByMangledNameInContextInMetadataState(
    size_t state, const char *name, size_t len, const sw_context_descriptor *ctx, const void *const *args) {
    return sw_type_by_mangled_name(name, len, ctx, args);
}
DX_FN(swift_getTypeByMangledNameInContextInMetadataState);
DX_EXPORT("_swift_getTypeByMangledNameInContextInMetadataState2",
          d_swift_getTypeByMangledNameInContextInMetadataState);

/* A GenericEnvironmentDescriptor (closures, key paths): flags (levels in
 * the low 12 bits, requirements in the next 16), cumulative parameter
 * counts per level, parameter descriptors, requirements. */
static void env_from_environment(struct sw_env *e, const uint32_t *genv, const void *const *args) {
    memset(e, 0, sizeof *e);
    e->args = args;
    if (!genv) return;
    unsigned levels = genv[0] & 0xFFF, nreqs = (genv[0] >> 12) & 0xFFFF;
    const uint16_t *counts = (const uint16_t *)(genv + 1);
    for (unsigned i = 0; i < levels && i < sizeof e->levels / sizeof *e->levels; i++)
        e->levels[e->nlevels++] = counts[i];
    e->nparams = levels ? counts[levels - 1] : 0;
    e->params = (const uint8_t *)(counts + levels);
    uintptr_t r = ((uintptr_t)(e->params + e->nparams) + 3) & ~(uintptr_t)3;
    e->nreqs = nreqs;
    e->reqs = (const sw_generic_requirement *)r;
}
static const sw_metadata *d_swift_getTypeByMangledNameInEnvironment(const char *name, size_t len,
                                                                    const uint32_t *genv,
                                                                    const void *const *args) {
    struct sw_env e;
    env_from_environment(&e, genv, args);
    return sw_type_in_env(name, len, &e);
}
DX_FN(swift_getTypeByMangledNameInEnvironment);
DX_EXPORT("_swift_getTypeByMangledNameInEnvironment2", d_swift_getTypeByMangledNameInEnvironment);
const sw_metadata *sw_type_in_genv(const char *name, const uint32_t *genv, const void *const *args) {
    return d_swift_getTypeByMangledNameInEnvironment(name, sw_mangled_name_length(name), genv, args);
}
unsigned sw_genv_key_count(const uint32_t *genv) {
    struct sw_env e;
    env_from_environment(&e, genv, NULL);
    unsigned n = 0;
    for (unsigned i = 0; i < e.nparams; i++)
        if (e.params[i] & SW_GP_HAS_KEY_ARGUMENT) n++;
    for (unsigned i = 0; i < e.nreqs; i++)
        if (e.reqs[i].flags & 0x80) n++;
    return n;
}
static const sw_metadata *d_swift_getTypeByMangledNameInEnvironmentInMetadataState(
    size_t state, const char *name, size_t len, const uint32_t *genv, const void *const *args) {
    return d_swift_getTypeByMangledNameInEnvironment(name, len, genv, args);
}
DX_FN(swift_getTypeByMangledNameInEnvironmentInMetadataState);
DX_EXPORT("_swift_getTypeByMangledNameInEnvironmentInMetadataState2",
          d_swift_getTypeByMangledNameInEnvironmentInMetadataState);

/* Opaque result types ("some P"): underlying type or conformance #index,
 * given the opaque type's key generic arguments. Conformance entries are
 * mangled as a symbolic reference to a witness table accessor, so both go
 * through the same resolution. */
static sw_response d_swift_getOpaqueTypeMetadata2(sw_request req, const void *const *args,
                                                 const sw_context_descriptor *d, unsigned index) {
    const char *name = opaque_underlying(d, index);
    sw_response r = {NULL, 0};
    if (name) r.value = sw_type_by_mangled_name(name, sw_mangled_name_length(name), d, args);
    return r;
}
DX_FN(swift_getOpaqueTypeMetadata2);
DX_EXPORT("_swift_getOpaqueTypeMetadata", d_swift_getOpaqueTypeMetadata2);
static const sw_witness_table *d_swift_getOpaqueTypeConformance2(const void *const *args,
                                                                const sw_context_descriptor *d,
                                                                unsigned index) {
    return (const sw_witness_table *)d_swift_getOpaqueTypeMetadata2(0, args, d, index).value;
}
DX_FN(swift_getOpaqueTypeConformance2);
DX_EXPORT("_swift_getOpaqueTypeConformance", d_swift_getOpaqueTypeConformance2);
