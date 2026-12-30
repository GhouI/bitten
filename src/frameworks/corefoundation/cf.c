#include <math.h>
#include <string.h>

#include "cf.h"

/* Generic entry points accept three kinds of object: CF objects, constant
 * strings emitted by the compiler, and ordinary Objective-C objects (which
 * collections with the "CFType" callbacks may hold). */
void *dx_objc_retain(void *);
void dx_objc_release(void *);
unsigned long cf_objc_hash(const void *object);
Boolean cf_objc_equal(const void *left, const void *right);

const void *d_CFRetain(const void *object) {
    struct cf_object *o = (struct cf_object *)object;
    if (!o || cf_is_constant(o)) return object;
    if (!cf_is_cf(o)) return dx_objc_retain(o);
    if (atomic_load_explicit(&o->refs, memory_order_relaxed) != LONG_MAX)
        atomic_fetch_add_explicit(&o->refs, 1, memory_order_relaxed);
    return object;
}
DX_FN(CFRetain);

extern int dx_objc_weak_custom_rr;
void dx_objc_weak_referent_dying(void *obj);
void d_CFRelease(const void *object) {
    struct cf_object *o = (struct cf_object *)object;
    if (!o || cf_is_constant(o)) return;
    if (!cf_is_cf(o)) {
        dx_objc_release(o);
        return;
    }
    if (atomic_load_explicit(&o->refs, memory_order_relaxed) == LONG_MAX) return;
    if (atomic_fetch_sub_explicit(&o->refs, 1, memory_order_acq_rel) == 1) {
        if (dx_objc_weak_custom_rr) dx_objc_weak_referent_dying(o);
        if (o->ops && o->ops->destroy) o->ops->destroy(o);
        free(o);
    }
}
DX_FN(CFRelease);

extern void *dx_objc_autorelease(void *);
static const void *d_CFAutorelease(const void *object) {
    return object ? dx_objc_autorelease((void *)object) : NULL;
}
DX_FN(CFAutorelease);
/* For the garbage collector, which left macOS in 10.12. */
static const void *d_CFMakeCollectable(const void *object) { return object; }
DX_FN(CFMakeCollectable);

unsigned long cf_objc_type_id(const void *object);
CFTypeID d_CFGetTypeID(const void *object) {
    const struct cf_object *o = cf_resolve(object);
    if (!o) return 0;
    if (cf_is_cf(o)) return o->type;
    return cf_objc_type_id(o);
}
DX_FN(CFGetTypeID);

static CFIndex d_CFGetRetainCount(const void *object) {
    const struct cf_object *o = object;
    if (!o) return 0;
    if (cf_is_constant(o) || !cf_is_cf(o)) return LONG_MAX;
    return atomic_load_explicit(&o->refs, memory_order_relaxed);
}
DX_FN(CFGetRetainCount);

Boolean d_CFEqual(const void *left, const void *right) {
    if (left == right) return 1;
    if (!left || !right) return 0;
    left = cf_resolve(left);
    right = cf_resolve(right);
    if (left == right) return 1;
    if (!cf_is_cf(left) || !cf_is_cf(right)) return cf_objc_equal(left, right);
    const struct cf_object *o = left;
    return o->type == ((const struct cf_object *)right)->type && o->ops && o->ops->equal &&
           o->ops->equal(left, right);
}
DX_FN(CFEqual);

CFHashCode d_CFHash(const void *object) {
    const struct cf_object *o = cf_resolve(object);
    if (o && !cf_is_cf(o)) return cf_objc_hash(o);
    return o && o->ops && o->ops->hash ? o->ops->hash(o) : (uintptr_t)o;
}
DX_FN(CFHash);

static const char *type_name(CFTypeID type) {
    static const char *const names[] = {
        [CF_ALLOCATOR] = "CFAllocator", [CF_BOOLEAN] = "CFBoolean", [CF_NULL] = "CFNull",
        [CF_NUMBER] = "CFNumber", [CF_DATA] = "CFData", [CF_STRING] = "CFString",
        [CF_ARRAY] = "CFArray", [CF_DICTIONARY] = "CFDictionary", [CF_SET] = "CFSet",
        [CF_DATE] = "CFDate", [CF_ERROR] = "CFError", [CF_LOCALE] = "CFLocale",
        [CF_UUID] = "CFUUID", [CF_URL] = "CFURL", [CF_SEC_CERTIFICATE] = "SecCertificate",
        [CF_SEC_POLICY] = "SecPolicy", [CF_SEC_TRUST] = "SecTrust", [CF_SSL_CONTEXT] = "SSLContext", [CF_SEC_KEYCHAIN_ITEM] = "SecKeychainItem",
        [CF_CG_COLORSPACE] = "CGColorSpace", [CF_CG_COLOR] = "CGColor", [CF_CG_PATH] = "CGPath",
        [CF_CG_CONTEXT] = "CGContext", [CF_CG_IMAGE] = "CGImage", [CF_CG_GRADIENT] = "CGGradient",
        [CF_CG_PATTERN] = "CGPattern", [CF_CG_FUNCTION] = "CGFunction", [CF_CG_SHADING] = "CGShading",
        [CF_CG_PROVIDER] = "CGDataProvider", [CF_CG_EVENT] = "CGEvent",
        [CF_ATTRIBUTED_STRING] = "CFAttributedString", [CF_CT_FONT] = "CTFont",
        [CF_CT_DESCRIPTOR] = "CTFontDescriptor", [CF_CT_LINE] = "CTLine", [CF_CT_RUN] = "CTRun",
        [CF_CT_COLLECTION] = "CTFontCollection",
        [CF_CT_TYPESETTER] = "CTTypesetter", [CF_CT_PARAGRAPH_STYLE] = "CTParagraphStyle",
        [CF_READ_STREAM] = "CFReadStream", [CF_URL_ENUMERATOR] = "CFURLEnumerator", [CF_BAG] = "CFBag",
        [CF_SC_REACHABILITY] = "SCNetworkReachability", [CF_SC_STORE] = "SCDynamicStore", [CF_NW_OBJECT] = "OS_nw_object", [CF_HISHAPE] = "HIShape",
        [CF_PASTEBOARD] = "Pasteboard",
        [CF_DA_SESSION] = "DASession", [CF_DA_DISK] = "DADisk", [CF_DA_DISSENTER] = "DADissenter",
        [CF_CG_PDF_DOCUMENT] = "CGPDFDocument", [CF_CG_PDF_PAGE] = "CGPDFPage",
        [CF_CG_LAYER] = "CGLayer", [CF_MACH_PORT] = "CFMachPort",
        [CF_AX_ELEMENT] = "AXUIElement", [CF_AX_VALUE] = "AXValue", [CF_AX_MARKER] = "AXTextMarker", [CF_AX_MARKER_RANGE] = "AXTextMarkerRange", [CF_AX_OBSERVER] = "AXObserver", [CF_HOST] = "CFHost",
        [CF_CV_PIXEL_BUFFER] = "CVPixelBuffer", [CF_CV_PIXEL_BUFFER_POOL] = "CVPixelBufferPool",
        [CF_CV_METAL_TEXTURE_CACHE] = "CVMetalTextureCache", [CF_CV_METAL_TEXTURE] = "CVMetalTexture", [CF_CV_DISPLAY_LINK] = "CVDisplayLink",
        [CF_CM_BLOCK_BUFFER] = "CMBlockBuffer", [CF_CM_SAMPLE_BUFFER] = "CMSampleBuffer",
        [CF_CM_FORMAT] = "CMFormatDescription", [CF_CM_SIMPLE_QUEUE] = "CMSimpleQueue",
        [CF_CM_CLOCK] = "CMClock", [CF_CM_TIMEBASE] = "CMTimebase", [CF_VT_PIXEL_TRANSFER] = "VTPixelTransferSession",
        [CF_FILE_SECURITY] = "CFFileSecurity", [CF_STRING_TOKENIZER] = "CFStringTokenizer", [CF_BINARY_HEAP] = "CFBinaryHeap",
        [CF_VT_PIXEL_ROTATION] = "VTPixelRotationSession",
        [CF_BIT_VECTOR] = "CFBitVector", [CF_TREE] = "CFTree",
    };
    return type < sizeof names / sizeof *names ? names[type] : NULL;
}
static struct cf_string *d_CFCopyTypeIDDescription(CFTypeID type) {
    const char *name = type_name(type);
    return name ? d_CFStringCreateWithCString(NULL, name, CF_UTF8) : NULL;
}
DX_FN(CFCopyTypeIDDescription);

struct cf_string *d_CFCopyDescription(const void *object) {
    const struct cf_object *o = cf_resolve(object);
    if (o && !cf_is_cf(o)) return d_CFStringCreateWithCString(NULL, "<Objective-C object>", CF_UTF8);
    if (o && o->ops && o->ops->describe) return o->ops->describe(o);
    char buf[64];
    if (!o) return d_CFStringCreateWithCString(NULL, "(null)", CF_UTF8);
    const char *name = type_name(o->type);
    snprintf(buf, sizeof buf, "<%s %p>", name ? name : "CFType", object);
    return d_CFStringCreateWithCString(NULL, buf, CF_UTF8);
}
DX_FN(CFCopyDescription);

static void d_CFShow(const void *object) {
    struct cf_string *desc = d_CFCopyDescription(object);
    const char *s = d_CFStringGetCStringPtr(desc, CF_UTF8);
    if (s) fprintf(stderr, "%s\n", s);
    d_CFRelease(desc);
}
DX_FN(CFShow);

static struct cf_object system_allocator = CF_STATIC(CF_ALLOCATOR, NULL);
static struct cf_object malloc_allocator = CF_STATIC(CF_ALLOCATOR, NULL);
static struct cf_object malloc_zone_allocator = CF_STATIC(CF_ALLOCATOR, NULL);
static struct cf_object null_allocator = CF_STATIC(CF_ALLOCATOR, NULL);
static struct cf_object use_context = CF_STATIC(CF_ALLOCATOR, NULL);
static const void *d_kCFAllocatorDefault;
const void *d_kCFAllocatorSystemDefault = &system_allocator;
static const void *d_kCFAllocatorMalloc = &malloc_allocator;
static const void *d_kCFAllocatorMallocZone = &malloc_zone_allocator;
DX_EXPORT("_kCFAllocatorMallocZone", &d_kCFAllocatorMallocZone);
const void *d_kCFAllocatorNull = &null_allocator;
DX_EXPORT("_kCFAllocatorDefault", &d_kCFAllocatorDefault);
DX_EXPORT("_kCFAllocatorSystemDefault", &d_kCFAllocatorSystemDefault);
DX_EXPORT("_kCFAllocatorMalloc", &d_kCFAllocatorMalloc);
DX_EXPORT("_kCFAllocatorNull", &d_kCFAllocatorNull);
CF_TYPE_ID(CFAllocator, CF_ALLOCATOR);

/* An allocator of the program's own. It serves what the program asks it for
 * and what it is to free; CF's own objects stay in malloc's memory. */
struct allocator_context {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *);
    void (*release)(const void *);
    const struct cf_string *(*describe)(const void *);
    void *(*allocate)(CFIndex size, unsigned long hint, void *info);
    void *(*reallocate)(void *ptr, CFIndex size, unsigned long hint, void *info);
    void (*deallocate)(void *ptr, void *info);
    CFIndex (*preferred)(CFIndex size, unsigned long hint, void *info);
};
struct cf_custom_allocator {
    struct cf_object base;
    struct allocator_context context;
};
static void allocator_destroy(void *object) {
    struct cf_custom_allocator *a = object;
    if (a->context.release) a->context.release(a->context.info);
}
static const struct cf_ops allocator_ops = {.destroy = allocator_destroy};
static const struct allocator_context *custom(const void *allocator) {
    const struct cf_custom_allocator *a = allocator;
    return a && a->base.ops == &allocator_ops ? &a->context : NULL;
}
static const void *d_kCFAllocatorUseContext = &use_context;
DX_EXPORT("_kCFAllocatorUseContext", &d_kCFAllocatorUseContext);

static const void *d_CFAllocatorCreate(const void *allocator, const struct allocator_context *context) {
    struct cf_custom_allocator *a = context ? cf_alloc(NULL, sizeof *a, CF_ALLOCATOR, &allocator_ops) : NULL;
    if (!a) return NULL;
    a->context = *context;
    if (context->retain) a->context.info = (void *)context->retain(context->info);
    return a;
}
DX_FN(CFAllocatorCreate);
static void d_CFAllocatorGetContext(const void *allocator, struct allocator_context *out) {
    const struct allocator_context *c = custom(allocator);
    if (c) *out = *c;
    else memset(out, 0, sizeof *out);
}
DX_FN(CFAllocatorGetContext);

static const void *d_CFAllocatorGetDefault(void);
static void *d_CFAllocatorAllocate(const void *allocator, CFIndex size, unsigned long hint) {
    if (!allocator) allocator = d_CFAllocatorGetDefault();
    const struct allocator_context *c = custom(allocator);
    if (allocator == d_kCFAllocatorNull || size <= 0) return NULL;
    return !c ? dx_malloc((size_t)size) : c->allocate ? c->allocate(size, hint, c->info) : NULL;
}
DX_FN(CFAllocatorAllocate);

void d_CFAllocatorDeallocate(const void *allocator, void *ptr) {
    if (!allocator) allocator = d_CFAllocatorGetDefault();
    const struct allocator_context *c = custom(allocator);
    if (allocator == d_kCFAllocatorNull || !ptr) return;
    if (!c) dx_free(ptr);
    else if (c->deallocate) c->deallocate(ptr, c->info);
}
DX_FN(CFAllocatorDeallocate);

static void *d_CFAllocatorReallocate(const void *allocator, void *ptr, CFIndex size, unsigned long hint) {
    if (!allocator) allocator = d_CFAllocatorGetDefault();
    const struct allocator_context *c = custom(allocator);
    if (!ptr) return d_CFAllocatorAllocate(allocator, size, hint);
    if (size <= 0) {
        d_CFAllocatorDeallocate(allocator, ptr);
        return NULL;
    }
    if (allocator == d_kCFAllocatorNull) return NULL;
    return !c ? dx_realloc(ptr, (size_t)size) : c->reallocate ? c->reallocate(ptr, size, hint, c->info) : NULL;
}
DX_FN(CFAllocatorReallocate);
static CFIndex d_CFAllocatorGetPreferredSizeForSize(const void *allocator, CFIndex size, unsigned long hint) {
    const struct allocator_context *c = custom(allocator);
    return c && c->preferred && size > 0 ? c->preferred(size, hint, c->info) : size;
}
DX_FN(CFAllocatorGetPreferredSizeForSize);

/* The typed calls name the kind of memory for malloc's own bookkeeping. */
static void *d_CFAllocatorAllocateBytes(const void *allocator, CFIndex size, unsigned long hint) { return d_CFAllocatorAllocate(allocator, size, hint); }
DX_FN(CFAllocatorAllocateBytes);
static void *d_CFAllocatorReallocateBytes(const void *allocator, void *ptr, CFIndex size, unsigned long hint) {
    return d_CFAllocatorReallocate(allocator, ptr, size, hint);
}
DX_FN(CFAllocatorReallocateBytes);
static void *d_CFAllocatorAllocateTyped(const void *allocator, CFIndex size, uint64_t type, unsigned long hint) {
    return d_CFAllocatorAllocate(allocator, size, hint);
}
DX_FN(CFAllocatorAllocateTyped);
static void *d_CFAllocatorReallocateTyped(const void *allocator, void *ptr, CFIndex size, uint64_t type, unsigned long hint) {
    return d_CFAllocatorReallocate(allocator, ptr, size, hint);
}
DX_FN(CFAllocatorReallocateTyped);

/* An allocator over a malloc zone. */
static void *zone_call(const char *name, void *zone, void *ptr, size_t size) {
    void *(*call)(void *, void *, size_t) = (void *(*)(void *, void *, size_t))dx_registry_lookup(name);
    return ptr ? call(zone, ptr, size) : ((void *(*)(void *, size_t))call)(zone, size);
}
static void *zone_allocate(CFIndex size, unsigned long hint, void *zone) { return zone_call("_malloc_zone_malloc", zone, NULL, (size_t)size); }
static void *zone_reallocate(void *ptr, CFIndex size, unsigned long hint, void *zone) { return zone_call("_malloc_zone_realloc", zone, ptr, (size_t)size); }
static void zone_deallocate(void *ptr, void *zone) { zone_call("_malloc_zone_free", zone, ptr, 0); }
static const void *d_CFAllocatorCreateWithZone(const void *allocator, void *zone) {
    struct allocator_context context = {.info = zone, .allocate = zone_allocate, .reallocate = zone_reallocate, .deallocate = zone_deallocate};
    return d_CFAllocatorCreate(allocator, &context);
}
DX_FN(CFAllocatorCreateWithZone);

/* Each thread has a default of its own. The object is kept for good: what
 * the thread made with it may outlive the setting. */
static _Thread_local const void *default_allocator;
static const void *d_CFAllocatorGetDefault(void) { return default_allocator ? default_allocator : d_kCFAllocatorSystemDefault; }
DX_FN(CFAllocatorGetDefault);
static void d_CFAllocatorSetDefault(const void *allocator) {
    if (allocator && d_CFGetTypeID(allocator) == CF_ALLOCATOR) default_allocator = d_CFRetain(allocator);
}
DX_FN(CFAllocatorSetDefault);

static const void *d_CFGetAllocator(const struct cf_object *object) {
    return cf_allocator(object ? object->allocator : NULL);
}
DX_FN(CFGetAllocator);

struct cf_boolean {
    struct cf_object base;
    Boolean value;
};
static struct cf_string *boolean_desc(const void *object) {
    const struct cf_boolean *b = object;
    return d___CFStringMakeConstantString(b->value ? "true" : "false");
}
static const struct cf_ops boolean_ops = {.describe = boolean_desc};
static struct cf_boolean boolean_true = {CF_STATIC(CF_BOOLEAN, &boolean_ops), 1};
static struct cf_boolean boolean_false = {CF_STATIC(CF_BOOLEAN, &boolean_ops), 0};
static struct cf_object null_value = CF_STATIC(CF_NULL, NULL);
const void *d_kCFBooleanTrue = &boolean_true;
const void *d_kCFBooleanFalse = &boolean_false;
static const void *d_kCFNull = &null_value;
DX_EXPORT("_kCFBooleanTrue", &d_kCFBooleanTrue);
DX_EXPORT("_kCFBooleanFalse", &d_kCFBooleanFalse);
DX_EXPORT("_kCFNull", &d_kCFNull);
/* The objects themselves, which Swift's literal bridging references. */
DX_EXPORT("___kCFBooleanTrue", &boolean_true);
DX_EXPORT("___kCFBooleanFalse", &boolean_false);
CF_TYPE_ID(CFBoolean, CF_BOOLEAN);
CF_TYPE_ID(CFNull, CF_NULL);
CF_TYPE_ID(CFBag, CF_BAG);

static Boolean d_CFBooleanGetValue(const struct cf_boolean *b) { return b && b->value; }
DX_FN(CFBooleanGetValue);

struct cf_number {
    struct cf_object base;
    CFIndex type;
    long double value;
};

/* CFNumber's private type for whole numbers beyond a signed 64-bit one, of
 * which only the unsigned 64-bit ones are made here (NSNumber.m). */
enum { SINT128 = 17 };
struct sint128 { int64_t high; uint64_t low; };

static CFIndex number_type(CFIndex type) {
    switch (type) {
    case 7: return 1;              /* char */
    case 8: return 2;              /* short */
    case 9: return 3;              /* int */
    case 10: case 11: case 14: case 15: return 4; /* long, long long, CFIndex, NSInteger */
    case 12: return 5;             /* float */
    case 13: case 16: return 6;    /* double, CGFloat */
    default: return type;
    }
}

static Boolean number_equal(const void *left, const void *right) {
    const struct cf_number *a = left, *b = right;
    return a->value == b->value || (isnan(a->value) && isnan(b->value));
}

static CFHashCode number_hash(const void *object) {
    const struct cf_number *n = object;
    double value = isnan(n->value) ? NAN : n->value == 0 ? 0 : (double)n->value;
    return cf_hash_bytes(&value, sizeof value);
}

static struct cf_string *number_desc(const void *object) {
    const struct cf_number *n = object;
    char buf[64];
    snprintf(buf, sizeof buf, "%.21Lg", n->value);
    return d_CFStringCreateWithCString(NULL, buf, CF_UTF8);
}
static const struct cf_ops number_ops = {.equal = number_equal, .hash = number_hash, .describe = number_desc};
CF_TYPE_ID(CFNumber, CF_NUMBER);

struct cf_number *d_CFNumberCreate(const void *allocator, CFIndex type, const void *value) {
    type = number_type(type);
    if (!value || type < 1 || (type > 6 && type != SINT128)) return NULL;
    long double num;
#define READ_NUMBER(code, c_type) \
    case code: { c_type x; memcpy(&x, value, sizeof x); num = x; break; }
    switch (type) {
    READ_NUMBER(1, int8_t)
    READ_NUMBER(2, int16_t)
    READ_NUMBER(3, int32_t)
    READ_NUMBER(4, int64_t)
    READ_NUMBER(5, float)
    READ_NUMBER(6, double)
    case SINT128: {
        struct sint128 x;
        memcpy(&x, value, sizeof x);
        if (x.high) return NULL;
        num = x.low;
        if (x.low <= INT64_MAX) type = 4;
        break;
    }
    default: return NULL;
    }
#undef READ_NUMBER
    struct cf_number *n = cf_alloc(allocator, sizeof *n, CF_NUMBER, &number_ops);
    if (n) {
        n->type = type;
        n->value = num;
    }
    return n;
}
DX_FN(CFNumberCreate);

Boolean d_CFNumberGetValue(const struct cf_number *n, CFIndex type, void *out) {
    n = CF_STR(n);
    if (!n || !out) return 0;
    long double value = n->value;
    if (n->type == SINT128 && number_type(type) < 5) { /* the lowest bits */
        uint64_t low = (uint64_t)value;
        memcpy(out, &low, (size_t)1 << (number_type(type) - 1));
        return 0;
    }
    if (type == SINT128) {
        struct sint128 x = {value < 0 ? -1 : 0, value < 0 ? (uint64_t)(int64_t)value : (uint64_t)value};
        memcpy(out, &x, sizeof x);
        return (value < 0 ? (long double)(int64_t)value : (long double)(uint64_t)value) == value;
    }
#define WRITE_INT(code, c_type, min, max) \
    case code: { \
        c_type x = isnan(value) ? 0 : value < min ? min : value > max ? max : (c_type)value; \
        memcpy(out, &x, sizeof x); \
        return (long double)x == value; \
    }
#define WRITE_FLOAT(code, c_type) \
    case code: { \
        c_type x = (c_type)value; \
        memcpy(out, &x, sizeof x); \
        return (long double)x == value || isnan(value); \
    }
    switch (number_type(type)) {
    WRITE_INT(1, int8_t, INT8_MIN, INT8_MAX)
    WRITE_INT(2, int16_t, INT16_MIN, INT16_MAX)
    WRITE_INT(3, int32_t, INT32_MIN, INT32_MAX)
    WRITE_INT(4, int64_t, INT64_MIN, INT64_MAX)
    WRITE_FLOAT(5, float)
    WRITE_FLOAT(6, double)
    default: return 0;
    }
#undef WRITE_INT
#undef WRITE_FLOAT
}
DX_FN(CFNumberGetValue);

static CFIndex d_CFNumberGetType(const struct cf_number *n) { n = CF_STR(n); return n ? n->type : 0; }
DX_FN(CFNumberGetType);

static Boolean d_CFNumberIsFloatType(const struct cf_number *n) { n = CF_STR(n); return n && (n->type == 5 || n->type == 6); }
DX_FN(CFNumberIsFloatType);

static CFIndex d_CFNumberGetByteSize(const struct cf_number *n) {
    n = CF_STR(n);
    static const CFIndex sizes[] = {0, 1, 2, 4, 8, 4, 8};
    return !n ? 0 : n->type == SINT128 ? 16 : sizes[n->type];
}
DX_FN(CFNumberGetByteSize);

static CFIndex d_CFNumberCompare(const struct cf_number *a, const struct cf_number *b, void *context) {
    a = CF_STR(a);
    b = CF_STR(b);
    if (isnan(a->value)) return isnan(b->value) ? 0 : signbit(b->value) ? 1 : -1;
    if (isnan(b->value)) return signbit(a->value) ? -1 : 1;
    return (a->value > b->value) - (a->value < b->value);
}
DX_FN(CFNumberCompare);

static struct cf_number not_a_number = {CF_STATIC(CF_NUMBER, &number_ops), 6, NAN}, positive_infinity = {CF_STATIC(CF_NUMBER, &number_ops), 6, INFINITY},
                        negative_infinity = {CF_STATIC(CF_NUMBER, &number_ops), 6, -INFINITY};
static const struct cf_number *d_kCFNumberNaN = &not_a_number, *d_kCFNumberPositiveInfinity = &positive_infinity,
                              *d_kCFNumberNegativeInfinity = &negative_infinity;
DX_EXPORT("_kCFNumberNaN", &d_kCFNumberNaN);
DX_EXPORT("_kCFNumberPositiveInfinity", &d_kCFNumberPositiveInfinity);
DX_EXPORT("_kCFNumberNegativeInfinity", &d_kCFNumberNegativeInfinity);

/* Numbers and dates are not objects in memory on a Mac but, nearly always,
 * values in the pointer itself, so a weak reference to one never
 * goes away (Flutter keeps its views in a table with weak number keys). Here
 * they are allocated: one that is weakly referenced is kept for good. */
void cf_weakly_referenced(void *object) {
    if (!cf_is_cf(object) || cf_is_constant(object)) return;
    struct cf_object *o = object;
    if (o->type != CF_NUMBER && o->type != CF_DATE) return;
    atomic_store_explicit(&o->refs, LONG_MAX, memory_order_relaxed);
}
