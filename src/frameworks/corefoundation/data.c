#include <string.h>

#include "cf.h"
#include "dx_objc.h"

struct cf_data {
    struct cf_object base;
    uint8_t *bytes;
    CFIndex length;
    size_t capacity;
    Boolean mutable;
    void (*release)(void *context, void *bytes, CFIndex length);
    void *release_context;
};
static void data_destroy(void *object) {
    struct cf_data *d = object;
    if (d->release) d->release(d->release_context, d->bytes, d->length);
    else free(d->bytes);
}
static Boolean data_equal(const void *left, const void *right) {
    const struct cf_data *a = left, *b = right;
    return a->length == b->length && (!a->length || !memcmp(a->bytes, b->bytes, a->length));
}
static CFHashCode data_hash(const void *object) {
    const struct cf_data *d = object;
    return cf_hash_bytes(d->bytes, d->length);
}
static const struct cf_ops data_ops = {.destroy = data_destroy, .equal = data_equal, .hash = data_hash};
CF_TYPE_ID(CFData, CF_DATA);

/* A program's own NSData, or a dispatch data object: its methods say. */
static const void *ask(const struct cf_data *d, const char *what) {
    static const void *(*send)(const void *, dx_sel);
    if (!send) send = dx_registry_lookup("_objc_msgSend");
    return send ? send(d, dx_sel_register(what)) : NULL;
}
static const uint8_t *bytes_of(const struct cf_data *d) { return cf_is_cf(d) ? d->bytes : ask(d, "bytes"); }
static CFIndex length_of(const struct cf_data *d) { return cf_is_cf(d) ? d->length : (CFIndex)ask(d, "length"); }

static struct cf_data *data_create(const void *allocator, CFIndex capacity, Boolean mutable) {
    if (capacity < 0) return NULL;
    struct cf_data *d = cf_alloc(allocator, sizeof *d, CF_DATA, &data_ops);
    if (!d) return NULL;
    d->mutable = mutable;
    if (capacity) {
        d->bytes = malloc(capacity);
        if (!d->bytes) { d_CFRelease(d); return NULL; }
        d->capacity = capacity;
    }
    return d;
}

struct cf_data *d_CFDataCreate(const void *allocator, const uint8_t *bytes, CFIndex length) {
    if (length && !bytes) return NULL;
    struct cf_data *d = data_create(allocator, length, 0);
    if (d) {
        if (length) memcpy(d->bytes, bytes, length);
        d->length = length;
    }
    return d;
}
DX_FN(CFDataCreate);

static void data_release_nothing(void *context, void *bytes, CFIndex length) {}
static void data_release_free(void *allocator, void *bytes, CFIndex length) {
    d_CFAllocatorDeallocate(allocator, bytes);
    if (allocator) d_CFRelease(allocator);
}

/* An immutable CFData that borrows bytes; release(context, bytes, length) runs once when it is destroyed. */
struct cf_data *bitten_cf_data_create_no_copy(const void *allocator, const uint8_t *bytes, CFIndex length,
                                             void (*release)(void *, void *, CFIndex), void *context) {
    if (length < 0 || (length && !bytes)) return NULL;
    struct cf_data *d = data_create(allocator, 0, 0);
    if (!d) return NULL;
    d->bytes = (uint8_t *)bytes;
    d->length = length;
    d->release = release ? release : data_release_nothing;
    d->release_context = context;
    return d;
}
DX_EXPORT("_bitten_cf_data_create_no_copy", bitten_cf_data_create_no_copy);

static struct cf_data *d_CFDataCreateWithBytesNoCopy(const void *allocator, const uint8_t *bytes, CFIndex length,
                                                     const void *bytesDeallocator) {
    struct cf_data *d = bitten_cf_data_create_no_copy(allocator, bytes, length, data_release_free, NULL);
    if (d && bytesDeallocator) d->release_context = (void *)d_CFRetain(bytesDeallocator);
    return d;
}
DX_FN(CFDataCreateWithBytesNoCopy);

static struct cf_data *d_CFDataCreateMutable(const void *allocator, CFIndex capacity) {
    return data_create(allocator, capacity, 1);
}
DX_FN(CFDataCreateMutable);

static struct cf_data *d_CFDataCreateCopy(const void *allocator, const struct cf_data *d) {
    if (!d) return NULL;
    /* borrowed bytes may change or go */
    if (cf_is_cf(d) && !d->mutable && !d->release && cf_allocator(d->base.allocator) == cf_allocator(allocator)) return (struct cf_data *)d_CFRetain(d);
    return d_CFDataCreate(allocator, bytes_of(d), length_of(d));
}
DX_FN(CFDataCreateCopy);

static struct cf_data *d_CFDataCreateMutableCopy(const void *allocator, CFIndex capacity,
                                                const struct cf_data *d) {
    if (!d || capacity < 0) return NULL;
    CFIndex length = length_of(d);
    struct cf_data *copy = data_create(allocator, capacity > length ? capacity : length, 1);
    if (copy) {
        if (length) memcpy(copy->bytes, bytes_of(d), length);
        copy->length = length;
    }
    return copy;
}
DX_FN(CFDataCreateMutableCopy);

const uint8_t *d_CFDataGetBytePtr(const struct cf_data *d) { return d ? bytes_of(d) : NULL; }
DX_FN(CFDataGetBytePtr);
CFIndex d_CFDataGetLength(const struct cf_data *d) { return d ? length_of(d) : 0; }
DX_FN(CFDataGetLength);
static uint8_t *d_CFDataGetMutableBytePtr(struct cf_data *d) { return d && cf_is_cf(d) && d->mutable ? d->bytes : NULL; }
DX_FN(CFDataGetMutableBytePtr);

static void d_CFDataGetBytes(const struct cf_data *d, CFRange range, uint8_t *buffer) {
    if (d && buffer && range.length && cf_range_valid(range, length_of(d)))
        memcpy(buffer, bytes_of(d) + range.location, range.length);
}
DX_FN(CFDataGetBytes);

static Boolean data_reserve(struct cf_data *d, CFIndex length) {
    void *bytes;
    if (!cf_grow(d->bytes, &d->capacity, length, 1, &bytes)) return 0;
    d->bytes = bytes;
    return 1;
}

static void d_CFDataSetLength(struct cf_data *d, CFIndex length) {
    if (!d || !d->mutable || length < 0 || !data_reserve(d, length)) return;
    if (length > d->length) memset(d->bytes + d->length, 0, length - d->length);
    d->length = length;
}
DX_FN(CFDataSetLength);

static void d_CFDataIncreaseLength(struct cf_data *d, CFIndex extra) {
    if (d && extra >= 0 && extra <= LONG_MAX - d->length)
        d_CFDataSetLength(d, d->length + extra);
}
DX_FN(CFDataIncreaseLength);

static void d_CFDataReplaceBytes(struct cf_data *d, CFRange range, const uint8_t *bytes, CFIndex length) {
    if (!d || !d->mutable || !cf_range_valid(range, d->length) || length < 0 ||
        length > LONG_MAX - (d->length - range.length) || (length && !bytes)) return;
    if (!length && !range.length) return;
    uint8_t *copy = NULL;
    if (length && (uintptr_t)bytes - (uintptr_t)d->bytes < d->capacity) {
        copy = malloc(length);
        if (!copy) return;
        memcpy(copy, bytes, length);
        bytes = copy;
    }
    CFIndex total = d->length - range.length + length;
    if (data_reserve(d, total)) {
        uint8_t *p = d->bytes + range.location;
        memmove(p + length, p + range.length, d->length - range.location - range.length);
        if (length) memcpy(p, bytes, length);
        d->length = total;
    }
    free(copy);
}
DX_FN(CFDataReplaceBytes);

void d_CFDataAppendBytes(struct cf_data *d, const uint8_t *bytes, CFIndex length) {
    if (d) d_CFDataReplaceBytes(d, (CFRange){d->length, 0}, bytes, length);
}
DX_FN(CFDataAppendBytes);

static void d_CFDataDeleteBytes(struct cf_data *d, CFRange range) {
    d_CFDataReplaceBytes(d, range, NULL, 0);
}
DX_FN(CFDataDeleteBytes);
