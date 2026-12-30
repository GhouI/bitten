#ifndef DX_CF_H
#define DX_CF_H

#include <limits.h>
#include <stdatomic.h>
#include <stdlib.h>

#include "dx.h"

typedef long CFIndex;
typedef unsigned long CFTypeID;
typedef unsigned long CFHashCode;
typedef unsigned char Boolean;
typedef uint32_t CFStringEncoding;
typedef struct { CFIndex location, length; } CFRange;

struct cf_string;
struct cf_data;
struct cf_array;
struct cf_dict;
struct cf_error;

enum cf_type {
    CF_ALLOCATOR = 1, CF_BOOLEAN, CF_NULL, CF_NUMBER, CF_DATA, CF_STRING,
    CF_ARRAY, CF_DICTIONARY, CF_SET, CF_DATE, CF_ERROR, CF_LOCALE, CF_UUID,
    CF_URL, CF_SEC_CERTIFICATE, CF_SEC_POLICY, CF_SEC_TRUST,
    /* CoreGraphics (src/frameworks/coregraphics) */
    CF_CG_COLORSPACE, CF_CG_COLOR, CF_CG_PATH, CF_CG_CONTEXT, CF_CG_IMAGE, CF_CG_GRADIENT,
    CF_CG_PROVIDER, CF_CG_EVENT,
    CF_ATTRIBUTED_STRING,
    /* CoreText (src/frameworks/coretext) */
    CF_CT_FONT, CF_CT_DESCRIPTOR, CF_CT_LINE, CF_CT_RUN, CF_CT_COLLECTION, CF_CT_TYPESETTER, CF_CT_PARAGRAPH_STYLE,
    /* Security's code signing, transforms and access control (security/) */
    CF_SEC_CODE, CF_SEC_TRANSFORM, CF_SEC_ACCESS_CONTROL, CF_SSL_CONTEXT, CF_SEC_KEYCHAIN_ITEM,

    /* ImageIO (coregraphics/imagesource.c) */
    CF_CG_IMAGE_SOURCE, CF_CG_IMAGE_DESTINATION, CF_CG_CONSUMER,
    /* Carbon Pasteboard Manager (carbon/pasteboard.c) */
    CF_PASTEBOARD,
    CF_READ_STREAM,
    CF_URL_ENUMERATOR,
    /* CoreVideo, CoreMedia and VideoToolbox */
    CF_CV_PIXEL_BUFFER, CF_CV_PIXEL_BUFFER_POOL, CF_CV_METAL_TEXTURE_CACHE, CF_CV_METAL_TEXTURE, CF_CV_DISPLAY_LINK,
    CF_CM_BLOCK_BUFFER, CF_CM_SAMPLE_BUFFER, CF_CM_FORMAT, CF_CM_SIMPLE_QUEUE, CF_CM_CLOCK, CF_CM_TIMEBASE,
    CF_VT_PIXEL_TRANSFER, CF_VT_PIXEL_ROTATION,
    CF_BAG,
    /* SCDynamicStore and SCNetworkReachability, and Network.framework's objects */
    CF_SC_STORE, CF_NW_OBJECT, CF_SC_REACHABILITY,
    /* HIServices regions (carbon/hishape.c) */
    CF_HISHAPE,
    /* CoreGraphics' patterns, functions and shadings */
    CF_CG_PATTERN, CF_CG_FUNCTION, CF_CG_SHADING,
    CF_BINARY_HEAP,
    CF_FILE_SECURITY, CF_STRING_TOKENIZER,
    CF_CG_PDF_DOCUMENT, CF_CG_PDF_PAGE,
    CF_CG_LAYER, CF_MACH_PORT,
    /* HIServices accessibility (carbon/ax.c), and CFHost (network/host.c) */
    CF_AX_ELEMENT, CF_AX_VALUE, CF_AX_MARKER, CF_AX_MARKER_RANGE, CF_AX_OBSERVER, CF_HOST,
    /* Security's keys, identities, keychains, searches and access lists */
    CF_SEC_KEY, CF_SEC_IDENTITY, CF_SEC_KEYCHAIN, CF_SEC_KEYCHAIN_SEARCH, CF_SEC_IDENTITY_SEARCH, CF_SEC_POLICY_SEARCH,
    CF_SEC_ACCESS, CF_SEC_ACL, CF_SEC_TRUSTED_APPLICATION,
    /* DiskArbitration */
    CF_DA_SESSION, CF_DA_DISK, CF_DA_DISSENTER,
    CF_BIT_VECTOR, CF_TREE,
    CF_TYPE_COUNT
};
_Static_assert(CF_TYPE_COUNT <= 128, "CF_TYPE_MAX");

struct cf_ops {
    void (*destroy)(void *);
    Boolean (*equal)(const void *, const void *);
    CFHashCode (*hash)(const void *);
    struct cf_string *(*describe)(const void *);
};
/* Every CF object is also an Objective-C object ("toll-free bridging"):
 * the first word is an isa pointer to the class for its CF type. The class
 * objects live in cf_classes[], indexed by CF type (bridge.c). */
struct cf_class_slot {
    void *words[5];
};
#define CF_TYPE_MAX 128
extern struct cf_class_slot cf_classes[CF_TYPE_MAX];

struct cf_object {
    void *isa;
    CFTypeID type;
    _Atomic CFIndex refs;
    const struct cf_ops *ops;
    const void *allocator;
};

#define CF_STATIC(type_id, methods) {&cf_classes[type_id], type_id, ATOMIC_VAR_INIT(LONG_MAX), methods, NULL}
#define CF_TYPE_ID(name, type_id) \
    static CFTypeID d_##name##GetTypeID(void) { return type_id; } \
    DX_FN(name##GetTypeID)

extern const void *d_kCFAllocatorNull;
extern const void *d_kCFAllocatorSystemDefault;
extern const void *d_kCFBooleanTrue;
extern const void *d_kCFBooleanFalse;

/* What an object made with `allocator` names as its own: never one the
 * program made, which holds none of the object's memory. */
static inline const void *cf_allocator(const void *allocator) {
    const struct cf_object *a = allocator;
    return a && !a->ops ? a : d_kCFAllocatorSystemDefault;
}
/* Frees memory handed over with the allocator that made it (cf.c). */
void d_CFAllocatorDeallocate(const void *allocator, void *ptr);

static inline void *cf_alloc(const void *allocator, size_t size, CFTypeID type,
                             const struct cf_ops *ops) {
    if (allocator == d_kCFAllocatorNull) return NULL;
    struct cf_object *object = calloc(1, size);
    if (!object) return NULL;
    object->isa = &cf_classes[type];
    object->type = type;
    atomic_init(&object->refs, 1);
    object->ops = ops;
    object->allocator = cf_allocator(allocator);
    return object;
}

static inline Boolean cf_range_valid(CFRange range, CFIndex count) {
    return range.location >= 0 && range.location <= count &&
           range.length >= 0 && range.length <= count - range.location;
}

static inline CFHashCode cf_hash_bytes(const void *bytes, size_t size) {
    const unsigned char *p = bytes;
    CFHashCode hash = 14695981039346656037UL;
    for (size_t i = 0; i < size; i++) hash = (hash ^ p[i]) * 1099511628211UL;
    return hash;
}

static inline Boolean cf_grow(void *old, size_t *capacity, size_t needed, size_t width, void **out) {
    *out = old;
    if (needed <= *capacity) return 1;
    if (needed > SIZE_MAX / width) return 0;
    size_t n = *capacity > SIZE_MAX / width / 2 ? needed : *capacity * 2;
    if (n < 8 && SIZE_MAX / width >= 8) n = 8;
    if (n < needed) n = needed;
    void *p = realloc(old, n * width);
    if (!p) return 0;
    *out = p;
    *capacity = n;
    return 1;
}

/* bridge.c: tell CF objects, compiler-emitted constant strings and plain
 * Objective-C objects apart. cf_resolve() maps a constant string to its CF
 * shadow object and returns anything else unchanged. */
int cf_is_cf(const void *object);
int cf_is_constant_string(const void *object);
/* Constant strings, collections and numbers the compiler emitted. */
int cf_is_constant(const void *object);
const void *cf_resolve(const void *object);
#define CF_STR(x) ((__typeof__(x))cf_resolve(x))
struct cf_string *cf_string_from_constant(const void *constant);
/* A program's own kind of NSArray, NSDictionary or NSSet: what it holds now as
 * a collection of ours, kept by the autorelease pool; and a message to it with
 * up to two words. */
const void *cf_objc_collection(const void *object);
void cf_objc_send(const void *object, const char *selector, const void *first, const void *second);
int cf_objc_responds(const void *object, const char *selector);

const void *d_CFRetain(const void *object);
void d_CFRelease(const void *object);
CFTypeID d_CFGetTypeID(const void *object);
Boolean d_CFEqual(const void *left, const void *right);
CFHashCode d_CFHash(const void *object);
struct cf_string *d_CFCopyDescription(const void *object);
struct cf_number;
struct cf_number *d_CFNumberCreate(const void *allocator, CFIndex type, const void *value);
Boolean d_CFNumberGetValue(const struct cf_number *n, CFIndex type, void *out);

enum {
    CF_MAC_ROMAN = 0, CF_UTF16 = 0x100, CF_LATIN1 = 0x201, CF_ASCII = 0x600,
    CF_UTF8 = 0x08000100, CF_UTF16BE = 0x10000100, CF_UTF16LE = 0x14000100,
    CF_UTF32 = 0x0c000100, CF_UTF32BE = 0x18000100, CF_UTF32LE = 0x1c000100,
};
struct cf_string *d_CFStringCreateWithCString(const void *, const char *, CFStringEncoding);
struct cf_string *d_CFStringCreateCopy(const void *, const struct cf_string *);
const char *d_CFStringGetCStringPtr(const struct cf_string *, CFStringEncoding);
Boolean d_CFStringGetCString(const struct cf_string *, char *, CFIndex, CFStringEncoding);
struct cf_string *d___CFStringMakeConstantString(const char *);
CFIndex d_CFStringGetLength(const struct cf_string *);
void d_CFStringGetCharacters(const struct cf_string *, CFRange, uint16_t *);
uint16_t d_CFStringGetCharacterAtIndex(const struct cf_string *, CFIndex);
struct cf_string *d_CFStringCreateWithCharacters(const void *, const uint16_t *, CFIndex);
struct cf_string *d_CFStringCreateMutable(const void *, CFIndex);
struct cf_string *d_CFStringCreateMutableCopy(const void *, CFIndex, const struct cf_string *);
void d_CFStringFold(struct cf_string *, unsigned long options, const void *locale);
void d_CFStringAppendCharacters(struct cf_string *, const uint16_t *units, CFIndex count);
void d_CFStringReplace(struct cf_string *, CFRange, const struct cf_string *);
void d_CFStringAppend(struct cf_string *, const struct cf_string *);
void d_CFStringSetString(struct cf_string *, const struct cf_string *);
CFIndex d_CFStringCompare(const struct cf_string *, const struct cf_string *, unsigned long);
CFIndex d_CFStringCompareWithOptionsAndLocale(const struct cf_string *a, const struct cf_string *b, CFRange range,
                                              unsigned long options, const void *locale);
Boolean d_CFStringFindWithOptions(const struct cf_string *s, const struct cf_string *pin, CFRange range, unsigned long options, CFRange *found);
CFRange d_CFStringGetRangeOfComposedCharactersAtIndex(const struct cf_string *s, CFIndex index);
Boolean d_CFCharacterSetIsLongCharacterMember(const void *set, uint32_t character);
struct cf_string *d_CFStringCreateWithBytes(const void *, const uint8_t *, CFIndex, CFStringEncoding, Boolean);

CFIndex d_CFStringGetMaximumSizeForEncoding(CFIndex, CFStringEncoding);
CFIndex d_CFStringGetBytes(const struct cf_string *, CFRange, CFStringEncoding, uint8_t, Boolean, uint8_t *, CFIndex, CFIndex *);
struct cf_data *d_CFStringCreateExternalRepresentation(const void *, const struct cf_string *, CFStringEncoding, uint8_t);

/* What NSLocale answers for a key, kept for the life of the program (bundle.c). */
const void *cf_locale_value(const struct cf_string *identifier, const struct cf_string *key);

struct cf_data *d_CFDataCreate(const void *, const uint8_t *, CFIndex);
struct cf_data *d_CFDataCreateMutable(const void *, CFIndex);
const uint8_t *d_CFDataGetBytePtr(const struct cf_data *);
CFIndex d_CFDataGetLength(const struct cf_data *);
void d_CFDataAppendBytes(struct cf_data *, const uint8_t *, CFIndex);

struct cf_callbacks {
    CFIndex version;
    const void *(*retain)(const void *, const void *);
    void (*release)(const void *, const void *);
    struct cf_string *(*describe)(const void *);
    Boolean (*equal)(const void *, const void *);
};
extern const struct cf_callbacks d_kCFTypeArrayCallBacks;
struct cf_array *d_CFArrayCreate(const void *, const void **, CFIndex, const struct cf_callbacks *);
struct cf_array *d_CFArrayCreateCopy(const void *, const struct cf_array *);
CFIndex d_CFArrayGetCount(const struct cf_array *);
const void *d_CFArrayGetValueAtIndex(const struct cf_array *, CFIndex);

struct cf_key_callbacks {
    struct cf_callbacks value;
    CFHashCode (*hash)(const void *);
};
extern const struct cf_key_callbacks d_kCFTypeDictionaryKeyCallBacks;
extern const struct cf_callbacks d_kCFTypeDictionaryValueCallBacks;
struct cf_dict *d_CFDictionaryCreateMutable(const void *, CFIndex, const struct cf_key_callbacks *, const struct cf_callbacks *);
void d_CFDictionarySetValue(struct cf_dict *, const void *, const void *);
struct cf_dict *d_CFDictionaryCreate(const void *, const void **, const void **, CFIndex,
                                    const struct cf_key_callbacks *, const struct cf_callbacks *);
struct cf_dict *d_CFDictionaryCreateCopy(const void *, const struct cf_dict *);
const void *d_CFDictionaryGetValue(const struct cf_dict *, const void *);

struct cf_array *d_CFArrayCreateMutable(const void *allocator, CFIndex capacity, const struct cf_callbacks *callbacks);
void d_CFArrayAppendValue(struct cf_array *a, const void *value);
void d_CFArrayRemoveValueAtIndex(struct cf_array *a, CFIndex index);
struct cf_dict *d_CFDictionaryCreateMutableCopy(const void *allocator, CFIndex capacity, const struct cf_dict *d);
CFIndex d_CFDictionaryGetCount(const struct cf_dict *d);
void d_CFDictionaryGetKeysAndValues(const struct cf_dict *d, const void **keys, const void **values);
void d_CFDictionaryRemoveValue(struct cf_dict *d, const void *key);

extern const struct cf_string *d_kCFErrorDomainPOSIX;
extern const struct cf_string *d_kCFErrorDomainOSStatus;
extern const struct cf_string *d_kCFErrorLocalizedDescriptionKey;
struct cf_error *d_CFErrorCreate(const void *, const struct cf_string *, CFIndex,
                               const struct cf_dict *);

/* A function Foundation exports, which is loaded if the program did not (format.c). */
void *cf_foundation_function(const char *name);
/* A class of Foundation's, which is loaded for it if the program did not. */
void *cf_foundation_class(const char *name);
void cf_load_foundation(void);

#endif
