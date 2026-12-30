/* NSMethodSignature (an Objective-C type encoding, split into the
 * argument and return types with their System V x86-64 classes) and
 * NSInvocation (arguments stored by value, invoked through dx_objc_invoke,
 * which loads registers and stack as the signature says, and captured from
 * message forwarding through dx_objc_forward_frame). */

#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

extern void dx_objc_invoke(void (*fn)(void), const uint64_t gp[6], const double fp[8], const uint64_t *stack,
                           size_t nstack, uint64_t out[4]);
extern void dx_objc_invoke_fpret(void (*fn)(void), const uint64_t gp[6], const double fp[8], const uint64_t *stack,
                                 size_t nstack, uint64_t out[4]);
extern void *bn_objc_retain(void *obj) __asm__("_objc_retain");
extern void bn_objc_release(void *obj) __asm__("_objc_release");
extern void *bn_objc_autorelease(void *obj) __asm__("_objc_autorelease");
extern void *_Block_copy(const void *block);
extern void _Block_release(const void *block);

/* How a value travels under System V x86-64 ABI: integer registers, vector
 * registers, x87 st(0) (long double return / stack arg), or memory. */
enum { K_VOID, K_INT, K_SSE, K_X87, K_MEMORY, K_MIXED };
typedef struct {
    char *type;      /* the encoding of this value alone */
    size_t size, align;
    int kind;        /* for an aggregate <= 16 bytes: per eightbyte below */
    int eight[2];    /* K_INT or K_SSE per eightbyte */
} bn_arg;

static const char *skip_qualifiers(const char *t) {
    while (*t && strchr("rnNoORVA", *t)) t++;
    return t;
}
static const char *skip_digits(const char *t) {
    while (*t == '-' || (*t >= '0' && *t <= '9')) t++;
    return t;
}
/* The end of one type in an encoding. */
static const char *type_end(const char *t) {
    t = skip_qualifiers(t);
    switch (*t) {
    case '{': case '(': {
        char open = *t, close = open == '{' ? '}' : ')';
        int depth = 0;
        for (; *t; t++) {
            if (*t == open) depth++;
            else if (*t == close && --depth == 0) return t + 1;
        }
        return t;
    }
    case '[': {
        int depth = 0;
        for (; *t; t++) {
            if (*t == '[') depth++;
            else if (*t == ']' && --depth == 0) return t + 1;
        }
        return t;
    }
    case '^': return type_end(t + 1);
    case '@':
        if (t[1] == '?') {
            if (t[2] != '<') return t + 2;
            int depth = 0;  /* the block's own signature */
            for (t += 2; *t; t++) {
                if (*t == '<') depth++;
                else if (*t == '>' && --depth == 0) return t + 1;
            }
            return t;
        }
        if (t[1] == '"') {
            const char *q = strchr(t + 2, '"');
            return q ? q + 1 : t + 1;
        }
        return t + 1;
    case 'b': return skip_digits(t + 1);
    case 0: return t;
    default: return t + 1;
    }
}

static void merge_class(int cls[2], size_t off, size_t size, int fcls) {
    if (!cls || !size) return;
    for (size_t b = off / 8; b <= (off + size - 1) / 8 && b < 2; b++) {
        if (cls[b] == -1) cls[b] = fcls;
        else if (cls[b] == fcls) continue;
        else if (cls[b] == K_MEMORY || fcls == K_MEMORY) cls[b] = K_MEMORY;
        else if (cls[b] == K_INT || fcls == K_INT) cls[b] = K_INT;
        else cls[b] = K_MEMORY;
    }
}

/* Size, alignment, and System V x86-64 per-eightbyte classes of a type.
 * When `cls` is non-NULL, leaf fields are merged at their exact byte offset
 * `base + field_off` into `cls[0..1]`, so nested structs, unions, and arrays
 * classify identically to the compiler. */
static void layout(const char *t, size_t *size, size_t *align, int cls[2], size_t base) {
    t = skip_qualifiers(t);
    size_t s = 0, a = 1;
    int c = K_INT;
    switch (*t) {
    case 'c': case 'C': case 'B': s = a = 1; break;
    case 's': case 'S': s = a = 2; break;
    case 'i': case 'I': s = a = 4; break;
    case 'l': case 'L': case 'q': case 'Q': case '@': case '#': case ':': case '*': case '^': case '?': s = a = 8; break;
    case 'f': s = a = 4; c = K_SSE; break;
    case 'd': s = a = 8; c = K_SSE; break;
    case 'D': s = a = 16; c = K_X87; break;
    case 'v': s = 0; a = 1; c = K_VOID; break;
    case '[': {
        const char *p = t + 1;
        size_t n = strtoul(p, NULL, 10);
        p = skip_digits(p);
        size_t es = 0, ea = 1;
        layout(p, &es, &ea, NULL, 0);
        if (cls && es) {
            for (size_t i = 0; i < n && base + i * es < 16; i++)
                layout(p, &es, &ea, cls, base + i * es);
        }
        *size = es * n;
        *align = ea;
        return;
    }
    case '{': case '(': {
        BOOL uni = *t == '(';
        const char *p = strchr(t, '=');
        const char *end = type_end(t) - 1;
        size_t off = 0, maxa = 1, maxs = 0;
        if (p && p < end) {
            p++;
            while (p < end) {
                if (*p == '"') {  /* a field name */
                    const char *q = strchr(p + 1, '"');
                    p = q ? q + 1 : end;
                    continue;
                }
                size_t fs = 0, fa = 1;
                layout(p, &fs, &fa, NULL, 0);
                if (!uni) off = (off + fa - 1) / fa * fa;
                size_t field_base = base + (uni ? 0 : off);
                if (cls && fs && field_base < 16)
                    layout(p, &fs, &fa, cls, field_base);
                if (uni) maxs = fs > maxs ? fs : maxs;
                else off += fs;
                if (fa > maxa) maxa = fa;
                p = type_end(p);
            }
        }
        s = uni ? maxs : off;
        a = maxa;
        s = (s + a - 1) / a * a;
        *size = s;
        *align = a;
        return;
    }
    default: s = a = 8; break;
    }
    merge_class(cls, base, s, c);
    *size = s;
    *align = a;
}

/* The size and alignment of the first type in an encoding; returns the
 * rest of the encoding. */
const char *NSGetSizeAndAlignment(const char *typePtr, NSUInteger *sizep, NSUInteger *alignp) {
    size_t size = 0, align = 1;
    layout(typePtr, &size, &align, NULL, 0);
    if (sizep) *sizep = size;
    if (alignp) *alignp = align;
    return skip_digits(type_end(typePtr));
}

static bn_arg parse_arg(const char *start, const char *end) {
    bn_arg a;
    size_t n = (size_t)(end - start);
    a.type = malloc(n + 1);
    memcpy(a.type, start, n);
    a.type[n] = 0;
    int cls[2] = {-1, -1};
    layout(a.type, &a.size, &a.align, cls, 0);
    const char *t = skip_qualifiers(a.type);
    if (*t == 'v' || a.size == 0) {
        a.kind = K_VOID;
        a.eight[0] = a.eight[1] = K_VOID;
    } else if (*t == 'D') {
        a.kind = K_X87;
        a.eight[0] = a.eight[1] = K_X87;
    } else if (*t == '{' || *t == '(' || *t == '[') {
        if (a.size > 16 || cls[0] == K_MEMORY || cls[1] == K_MEMORY ||
            cls[0] == K_X87 || cls[1] == K_X87) {
            a.kind = K_MEMORY;
            a.eight[0] = a.eight[1] = K_MEMORY;
        } else {
            a.eight[0] = cls[0] == -1 ? K_INT : cls[0];
            a.eight[1] = cls[1] == -1 ? K_INT : cls[1];
            a.kind = K_MIXED;
        }
    } else {
        a.kind = cls[0] == K_SSE ? K_SSE : (cls[0] == K_MEMORY ? K_MEMORY : K_INT);
        a.eight[0] = a.eight[1] = a.kind;
    }
    return a;
}

@implementation NSMethodSignature {
    char *_types;
    bn_arg _ret;
    bn_arg *_args;
    NSUInteger _count;
}
+ (NSMethodSignature *)signatureWithObjCTypes:(const char *)types {
    if (!types || !*types) return nil;
    NSMethodSignature *s = [[NSMethodSignature alloc] init];
    s->_types = strdup(types);
    const char *p = types;
    const char *e = type_end(p);
    s->_ret = parse_arg(p, e);
    p = skip_digits(e);
    NSUInteger cap = 8;
    s->_args = calloc(cap, sizeof(bn_arg));
    while (*p) {
        e = type_end(p);
        if (e == p) break;
        if (s->_count == cap) s->_args = realloc(s->_args, (cap *= 2) * sizeof(bn_arg));
        s->_args[s->_count++] = parse_arg(p, e);
        p = skip_digits(e);
    }
    return s;
}
- (void)dealloc {
    for (NSUInteger i = 0; i < _count; i++) free(_args[i].type);
    free(_args);
    free(_ret.type);
    free(_types);
}
- (NSUInteger)numberOfArguments { return _count; }
- (const char *)getArgumentTypeAtIndex:(NSUInteger)i {
    if (i >= _count) [NSException raise:NSInvalidArgumentException format:@"index %lu out of bounds", (unsigned long)i];
    return _args[i].type;
}
- (const char *)methodReturnType { return _ret.type; }
- (NSUInteger)methodReturnLength { return _ret.size; }
- (NSUInteger)frameLength {
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < _count; i++) n += (_args[i].size + 7) / 8 * 8;
    return n;
}
- (BOOL)isOneway { return _types[0] == 'V'; }
- (const char *)_bn_types { return _types; }
- (const bn_arg *)_bn_arg:(NSUInteger)i { return &_args[i]; }
- (const bn_arg *)_bn_ret { return &_ret; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSMethodSignature class]] && !strcmp(((NSMethodSignature *)o)->_types, _types); }
- (NSUInteger)hash { return strlen(_types); }
@end

@implementation NSObject (BittenMethodSignature)
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    Method m = class_getInstanceMethod(object_getClass(self), sel);
    return m ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)] : nil;
}
+ (NSMethodSignature *)instanceMethodSignatureForSelector:(SEL)sel {
    Method m = class_getInstanceMethod(self, sel);
    return m ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)] : nil;
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [self doesNotRecognizeSelector:invocation.selector];
}
@end

@interface NSProxy (BittenForwarding)
@end
@implementation NSProxy (BittenForwarding)
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel {
    (void)sel;
    return nil;
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [self doesNotRecognizeSelector:invocation.selector];
}
@end

/* Register allocation must agree when capturing and invoking a message.
 * A small aggregate spills as a whole if either register bank is full. */
static int word_kind(const bn_arg *a, size_t word) {
    return a->kind == K_MIXED ? a->eight[word] : a->kind;
}

static BOOL uses_registers(const bn_arg *a, size_t gp, size_t fp) {
    if (a->kind == K_MEMORY || a->kind == K_X87 || a->kind == K_VOID) return NO;
    size_t words = (a->size + 7) / 8, need_gp = 0, need_fp = 0;
    for (size_t w = 0; w < words; w++) {
        if (word_kind(a, w) == K_SSE) need_fp++;
        else need_gp++;
    }
    return gp + need_gp <= 6 && fp + need_fp <= 8;
}

static size_t align_stack(size_t words, size_t align) {
    return align > 8 ? (words + 1) & ~(size_t)1 : words;
}

/* Validate encodings that the forwarding capture and invocation dispatch
 * classify faithfully under System V x86-64 ABI. */
static BOOL can_forward_type(const char *t, BOOL in_aggregate) {
    t = skip_qualifiers(t);
    if (!*t) return NO;
    if (*t == 'v') return !in_aggregate;
    if (*t == 'D') return !in_aggregate;
    if (strchr("cCsSiIlLqQBfd@#:*^", *t)) return YES;
    if (*t == '{' || *t == '(') {
        char close = *t == '{' ? '}' : ')';
        const char *end = type_end(t) - 1, *p = strchr(t, '=');
        if (!p || p >= end || *end != close) return NO;
        for (p++; p < end;) {
            if (*p == '"') {
                const char *q = strchr(p + 1, '"');
                if (!q || q >= end) return NO;
                p = q + 1;
            } else {
                if (!can_forward_type(p, YES)) return NO;
                p = type_end(p);
            }
        }
        return p == end;
    }
    if (*t == '[') {
        const char *end = type_end(t) - 1;
        if (end <= t || *end != ']') return NO;
        const char *p = t + 1;
        if (*p < '0' || *p > '9') return NO;
        p = skip_digits(p);
        if (p >= end || !can_forward_type(p, YES)) return NO;
        return type_end(p) == end;
    }
    return NO;
}

@implementation NSInvocation {
    NSMethodSignature *_sig;
    uint8_t **_values;
    uint8_t *_ret;
    BOOL _retained;
    void **_retainedSlots; /* [0..n-1] arguments, [n] return value */
}

static void retain_slot(NSInvocation *inv, NSUInteger slot, const char *type, uint8_t *buf) {
    if (!inv->_retained || !inv->_retainedSlots) return;
    const char *t = skip_qualifiers(type);
    if (*t == '@') {
        void *newObj = *(void **)(void *)buf;
        void *oldObj = inv->_retainedSlots[slot];
        if (newObj == oldObj) return;
        if (t[1] == '?') {
            void *copied = newObj ? _Block_copy(newObj) : NULL;
            *(void **)(void *)buf = copied;
            inv->_retainedSlots[slot] = copied;
            if (oldObj) _Block_release(oldObj);
        } else {
            if (newObj) bn_objc_retain(newObj);
            inv->_retainedSlots[slot] = newObj;
            if (oldObj) bn_objc_release(oldObj);
        }
    } else if (*t == '*') {
        char *newStr = *(char **)(void *)buf;
        char *oldStr = (char *)inv->_retainedSlots[slot];
        if (newStr == oldStr) return;
        char *dup = newStr ? strdup(newStr) : NULL;
        *(char **)(void *)buf = dup;
        inv->_retainedSlots[slot] = dup;
        free(oldStr);
    }
}

static void release_all_slots(NSInvocation *inv) {
    if (!inv->_retained || !inv->_retainedSlots) return;
    NSUInteger n = inv->_sig.numberOfArguments;
    for (NSUInteger i = 0; i <= n; i++) {
        void *p = inv->_retainedSlots[i];
        if (!p) continue;
        inv->_retainedSlots[i] = NULL;
        const char *t = skip_qualifiers(i < n ? [inv->_sig getArgumentTypeAtIndex:i] : [inv->_sig methodReturnType]);
        if (*t == '@') {
            if (t[1] == '?') _Block_release(p);
            else bn_objc_release(p);
        } else if (*t == '*') {
            free(p);
        }
    }
}

+ (NSInvocation *)invocationWithMethodSignature:(NSMethodSignature *)sig {
    if (!sig) [NSException raise:NSInvalidArgumentException format:@"+[NSInvocation invocationWithMethodSignature:]: nil signature"];
    NSInvocation *inv = [[NSInvocation alloc] init];
    inv->_sig = sig;
    NSUInteger n = sig.numberOfArguments;
    inv->_values = calloc(n ? n : 1, sizeof(uint8_t *));
    for (NSUInteger i = 0; i < n; i++) inv->_values[i] = calloc(1, [sig _bn_arg:i]->size + 16);
    inv->_ret = calloc(1, sig.methodReturnLength + 32);
    return inv;
}

/* The arguments of a call in progress, read from its registers and stack;
 * nil if one has a type that cannot be placed. */
+ (NSInvocation *)_bn_captureSignature:(NSMethodSignature *)sig registers:(const uint64_t *)gp
                               vectors:(const uint64_t *)fp stack:(const uint64_t *)stack structReturn:(int)stret {
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    size_t ngp = (size_t)stret, nfp = 0, nstack = 0;
    for (NSUInteger i = 0; i < sig.numberOfArguments; i++) {
        const bn_arg *a = [sig _bn_arg:i];
        if (a->align > 16 || !a->size || !can_forward_type(a->type, NO)) return nil;
        if (uses_registers(a, ngp, nfp)) {
            size_t words = (a->size + 7) / 8;
            for (size_t w = 0; w < words; w++) {
                uint64_t word = word_kind(a, w) == K_SSE ? fp[nfp++] : gp[ngp++];
                size_t remaining = a->size - 8 * w;
                memcpy(inv->_values[i] + 8 * w, &word, remaining < 8 ? remaining : 8);
            }
        } else {
            nstack = align_stack(nstack, a->align);
            memcpy(inv->_values[i], stack + nstack, a->size);
            nstack += (a->size + 7) / 8;
        }
    }
    return inv;
}

+ (BOOL)_bittenForwardReceiver:(id)receiver selector:(SEL)sel registers:(const uint64_t *)gp
                       vectors:(const uint64_t *)fp stack:(const uint64_t *)stack
                          mode:(int)mode result:(uint64_t *)result {
    NSMethodSignature *sig = [receiver methodSignatureForSelector:sel];
    if (!sig || sig.numberOfArguments < 2) return NO;
    const bn_arg *r = [sig _bn_ret];
    int stret = (mode == 1);
    int fpret = (mode == 2);
    if (stret && r->kind != K_MEMORY) return NO;
    if (fpret && r->kind != K_X87) return NO;
    if (!stret && !fpret && (r->kind == K_MEMORY || r->kind == K_X87)) return NO;
    if (r->align > 16 || !can_forward_type(r->type, NO)) return NO;
    char arg0 = *skip_qualifiers([sig getArgumentTypeAtIndex:0]);
    char arg1 = *skip_qualifiers([sig getArgumentTypeAtIndex:1]);
    if ((arg0 != '@' && arg0 != '#') || arg1 != ':') return NO;

    NSInvocation *inv = [self _bn_captureSignature:sig registers:gp vectors:fp stack:stack structReturn:stret];
    if (!inv) return NO;

    [receiver forwardInvocation:inv];

    /* If forwardInvocation: retained the object return value on inv, keep it
     * alive in the caller's autorelease pool before inv is released here. */
    if (!stret && !fpret && inv->_retained && inv->_retainedSlots &&
        *skip_qualifiers(r->type) == '@') {
        void *keptRet = inv->_retainedSlots[sig.numberOfArguments];
        if (keptRet) bn_objc_autorelease(bn_objc_retain(keptRet));
    }

    memset(result, 0, 4 * sizeof(*result));
    if (stret) {
        if (gp[0]) memcpy((void *)(uintptr_t)gp[0], inv->_ret, r->size);
        result[0] = gp[0];
    } else if (fpret) {
        memcpy(result, inv->_ret, r->size <= 16 ? r->size : 16);
    } else if (r->kind != K_VOID) {
        size_t ngp = 0, nfp = 0;
        for (size_t w = 0; w < (r->size + 7) / 8; w++) {
            size_t slot = word_kind(r, w) == K_SSE ? 2 + nfp++ : ngp++;
            size_t remaining = r->size - 8 * w;
            memcpy(&result[slot], inv->_ret + 8 * w, remaining < 8 ? remaining : 8);
        }
    }
    return YES;
}

- (void)dealloc {
    release_all_slots(self);
    free(_retainedSlots);
    NSUInteger n = _sig.numberOfArguments;
    for (NSUInteger i = 0; i < n; i++) free(_values[i]);
    free(_values);
    free(_ret);
}

- (NSMethodSignature *)methodSignature { return _sig; }

- (void)retainArguments {
    if (_retained) return;
    _retained = YES;
    NSUInteger n = _sig.numberOfArguments;
    _retainedSlots = calloc(n + 1, sizeof(void *));
    for (NSUInteger i = 0; i < n; i++)
        retain_slot(self, i, [_sig getArgumentTypeAtIndex:i], _values[i]);
    retain_slot(self, n, [_sig methodReturnType], _ret);
}
- (BOOL)argumentsRetained { return _retained; }

- (id)target { return _sig.numberOfArguments ? *(__unsafe_unretained id *)(void *)_values[0] : nil; }
- (void)setTarget:(id)t {
    if (!_sig.numberOfArguments) return;
    *(__unsafe_unretained id *)(void *)_values[0] = t;
    retain_slot(self, 0, [_sig getArgumentTypeAtIndex:0], _values[0]);
}
- (SEL)selector { return _sig.numberOfArguments > 1 ? *(SEL *)_values[1] : NULL; }
- (void)setSelector:(SEL)s {
    if (_sig.numberOfArguments > 1) *(SEL *)_values[1] = s;
}
- (void)getArgument:(void *)buf atIndex:(NSInteger)i {
    if (i < 0 || (NSUInteger)i >= _sig.numberOfArguments) [NSException raise:NSRangeException format:@"bad argument index"];
    memcpy(buf, _values[i], [_sig _bn_arg:i]->size);
}
- (void)setArgument:(void *)buf atIndex:(NSInteger)i {
    if (i < 0 || (NSUInteger)i >= _sig.numberOfArguments) [NSException raise:NSRangeException format:@"bad argument index"];
    memcpy(_values[i], buf, [_sig _bn_arg:i]->size);
    retain_slot(self, (NSUInteger)i, [_sig getArgumentTypeAtIndex:(NSUInteger)i], _values[i]);
}
- (void)getReturnValue:(void *)buf { memcpy(buf, _ret, _sig.methodReturnLength); }
- (void)setReturnValue:(void *)buf {
    memcpy(_ret, buf, _sig.methodReturnLength);
    retain_slot(self, _sig.numberOfArguments, [_sig methodReturnType], _ret);
}
- (void)invokeWithTarget:(id)target {
    [self setTarget:target];
    [self invoke];
}
- (void)invoke {
    [self _bn_invokeOnTarget:self.target];
}

- (void)invokeUsingIMP:(IMP)function { [self _bn_invokeOnTarget:self.target function:function]; }

/* Dispatch with an explicit target without storing it in argument slot 0
 * (used by NSUndoManager so replaying an invocation never creates a strong
 * reference to its weak target). */
- (void)_bn_invokeOnTarget:(id)target { [self _bn_invokeOnTarget:target function:NULL]; }
/* A block is called by passing it as the target of its own function. */
- (void)_bn_invokeOnTarget:(id)target function:(IMP)function {
    const bn_arg *r = [_sig _bn_ret];
    if (!target) {
        memset(_ret, 0, r->size);
        retain_slot(self, _sig.numberOfArguments, r->type, _ret);
        return;
    }
    uint64_t gp[6] = {0}, out[4] = {0};
    double fp[8] = {0};
    NSUInteger ngp = 0, nfp = 0, nstack = 0, cap = 16;
    uint64_t *stack = calloc(cap, sizeof(uint64_t));
    BOOL sret = r->kind == K_MEMORY;
    BOOL fpret = r->kind == K_X87;
    if (sret) gp[ngp++] = (uint64_t)(uintptr_t)_ret;
    for (NSUInteger i = 0; i < _sig.numberOfArguments; i++) {
        const bn_arg *a = [_sig _bn_arg:i];
        uintptr_t receiver = (uintptr_t)(__bridge void *)target;
        const void *value = i == 0 ? &receiver : (const void *)_values[i];
        size_t words = (a->size + 7) / 8;
        if (uses_registers(a, ngp, nfp)) {
            for (size_t w = 0; w < words && w < 2; w++) {
                uint64_t word = 0;
                memcpy(&word, (const char *)value + 8 * w, a->size - 8 * w < 8 ? a->size - 8 * w : 8);
                if (word_kind(a, w) == K_SSE) {
                    memcpy(&fp[nfp++], &word, sizeof(word));
                } else {
                    gp[ngp++] = word;
                }
            }
        } else {
            size_t aligned = align_stack(nstack, a->align);
            if (aligned + words > cap) stack = realloc(stack, (cap = (aligned + words) * 2) * sizeof(uint64_t));
            if (aligned != nstack) stack[nstack++] = 0;
            memset(stack + nstack, 0, words * 8);
            memcpy(stack + nstack, value, a->size);
            nstack += words;
        }
    }
    if (fpret) {
        dx_objc_invoke_fpret(function ? (void (*)(void))function : (void (*)(void))objc_msgSend_fpret, gp, fp, stack, nstack, out);
    } else {
        IMP fn = function ?: sret ? (IMP)objc_msgSend_stret : (IMP)objc_msgSend;
        dx_objc_invoke((void (*)(void))fn, gp, fp, stack, nstack, out);
    }
    free(stack);
    if (fpret) {
        memcpy(_ret, out, r->size <= 16 ? r->size : 16);
    } else if (!sret && r->kind != K_VOID) {
        size_t ig = 0, ifp = 0;
        for (size_t w = 0; w < (r->size + 7) / 8; w++) {
            uint64_t word = word_kind(r, w) == K_SSE ? out[2 + ifp++] : out[ig++];
            size_t remaining = r->size - 8 * w;
            memcpy(_ret + 8 * w, &word, remaining < 8 ? remaining : 8);
        }
        retain_slot(self, _sig.numberOfArguments, r->type, _ret);
    }
}
@end
