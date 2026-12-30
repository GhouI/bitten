/* CFBitVector: a row of bits, the first in the high bit of the first byte. */
#include <string.h>

#include "cf.h"

struct cf_bits {
    struct cf_object base;
    uint8_t *bytes;
    CFIndex count;
    size_t capacity;
    Boolean mutable;
};
static void bits_destroy(void *object) { free(((struct cf_bits *)object)->bytes); }
static uint32_t d_CFBitVectorGetBitAtIndex(const struct cf_bits *v, CFIndex i) {
    return v && i >= 0 && i < v->count ? v->bytes[i / 8] >> (7 - i % 8) & 1 : 0;
}
DX_FN(CFBitVectorGetBitAtIndex);
static void put(struct cf_bits *v, CFIndex i, uint32_t bit) {
    uint8_t mask = (uint8_t)(0x80 >> i % 8);
    v->bytes[i / 8] = (uint8_t)(bit ? v->bytes[i / 8] | mask : v->bytes[i / 8] & ~mask);
}
static Boolean bits_equal(const void *left, const void *right) {
    const struct cf_bits *a = left, *b = right;
    if (a->count != b->count) return 0;
    for (CFIndex i = 0; i < a->count; i++)
        if (d_CFBitVectorGetBitAtIndex(a, i) != d_CFBitVectorGetBitAtIndex(b, i)) return 0;
    return 1;
}
static CFHashCode bits_hash(const void *object) {
    const struct cf_bits *v = object;
    return (CFHashCode)v->count * 31 + cf_hash_bytes(v->bytes, (size_t)v->count / 8);
}
static const struct cf_ops bits_ops = {.destroy = bits_destroy, .equal = bits_equal, .hash = bits_hash};
CF_TYPE_ID(CFBitVector, CF_BIT_VECTOR);

static Boolean set_count(struct cf_bits *v, CFIndex count) {
    void *bytes;
    if (count < 0 || !cf_grow(v->bytes, &v->capacity, (size_t)count / 8 + 1, 1, &bytes)) return 0;
    v->bytes = bytes;
    CFIndex old = v->count;
    v->count = count;
    for (CFIndex i = old; i < count; i++) put(v, i, 0);
    return 1;
}
static struct cf_bits *bits_create(const void *allocator, const uint8_t *bytes, CFIndex count, Boolean mutable) {
    struct cf_bits *v = cf_alloc(allocator, sizeof *v, CF_BIT_VECTOR, &bits_ops);
    if (!v) return NULL;
    if (!set_count(v, count)) { d_CFRelease(v); return NULL; }
    if (bytes) memcpy(v->bytes, bytes, ((size_t)count + 7) / 8);
    v->mutable = mutable;
    return v;
}
static struct cf_bits *d_CFBitVectorCreate(const void *allocator, const uint8_t *bytes, CFIndex count) {
    return bits_create(allocator, bytes, count, 0);
}
DX_FN(CFBitVectorCreate);
static struct cf_bits *d_CFBitVectorCreateCopy(const void *allocator, const struct cf_bits *v) {
    return v ? bits_create(allocator, v->bytes, v->count, 0) : NULL;
}
DX_FN(CFBitVectorCreateCopy);
/* The capacity is a hint. A new vector is empty until its count is set. */
static struct cf_bits *d_CFBitVectorCreateMutable(const void *allocator, CFIndex capacity) { return bits_create(allocator, NULL, 0, 1); }
DX_FN(CFBitVectorCreateMutable);
static struct cf_bits *d_CFBitVectorCreateMutableCopy(const void *allocator, CFIndex capacity, const struct cf_bits *v) {
    return v ? bits_create(allocator, v->bytes, v->count, 1) : NULL;
}
DX_FN(CFBitVectorCreateMutableCopy);

static CFIndex d_CFBitVectorGetCount(const struct cf_bits *v) { return v ? v->count : 0; }
DX_FN(CFBitVectorGetCount);
static CFIndex find(const struct cf_bits *v, CFRange range, uint32_t bit, int step) {
    if (!v || !cf_range_valid(range, v->count)) return -1;
    for (CFIndex i = step > 0 ? 0 : range.length - 1; i >= 0 && i < range.length; i += step)
        if (d_CFBitVectorGetBitAtIndex(v, range.location + i) == !!bit) return range.location + i;
    return -1;
}
static CFIndex d_CFBitVectorGetFirstIndexOfBit(const struct cf_bits *v, CFRange range, uint32_t bit) { return find(v, range, bit, 1); }
DX_FN(CFBitVectorGetFirstIndexOfBit);
static CFIndex d_CFBitVectorGetLastIndexOfBit(const struct cf_bits *v, CFRange range, uint32_t bit) { return find(v, range, bit, -1); }
DX_FN(CFBitVectorGetLastIndexOfBit);
static Boolean d_CFBitVectorContainsBit(const struct cf_bits *v, CFRange range, uint32_t bit) { return find(v, range, bit, 1) >= 0; }
DX_FN(CFBitVectorContainsBit);
static CFIndex d_CFBitVectorGetCountOfBit(const struct cf_bits *v, CFRange range, uint32_t bit) {
    CFIndex n = 0;
    if (!v || !cf_range_valid(range, v->count)) return 0;
    for (CFIndex i = 0; i < range.length; i++) n += d_CFBitVectorGetBitAtIndex(v, range.location + i) == !!bit;
    return n;
}
DX_FN(CFBitVectorGetCountOfBit);
static void d_CFBitVectorGetBits(const struct cf_bits *v, CFRange range, uint8_t *bytes) {
    if (!v || !bytes || !cf_range_valid(range, v->count)) return;
    for (CFIndex i = 0; i < range.length; i++) {
        if (i % 8 == 0) bytes[i / 8] = 0;
        bytes[i / 8] |= (uint8_t)(d_CFBitVectorGetBitAtIndex(v, range.location + i) << (7 - i % 8));
    }
}
DX_FN(CFBitVectorGetBits);

static void d_CFBitVectorSetCount(struct cf_bits *v, CFIndex count) { if (v && v->mutable) set_count(v, count); }
DX_FN(CFBitVectorSetCount);
static void d_CFBitVectorSetBits(struct cf_bits *v, CFRange range, uint32_t bit) {
    if (!v || !v->mutable || !cf_range_valid(range, v->count)) return;
    for (CFIndex i = 0; i < range.length; i++) put(v, range.location + i, bit);
}
DX_FN(CFBitVectorSetBits);
static void d_CFBitVectorSetBitAtIndex(struct cf_bits *v, CFIndex i, uint32_t bit) { d_CFBitVectorSetBits(v, (CFRange){i, 1}, bit); }
DX_FN(CFBitVectorSetBitAtIndex);
static void d_CFBitVectorSetAllBits(struct cf_bits *v, uint32_t bit) { d_CFBitVectorSetBits(v, (CFRange){0, d_CFBitVectorGetCount(v)}, bit); }
DX_FN(CFBitVectorSetAllBits);
static void d_CFBitVectorFlipBits(struct cf_bits *v, CFRange range) {
    if (!v || !v->mutable || !cf_range_valid(range, v->count)) return;
    for (CFIndex i = 0; i < range.length; i++) put(v, range.location + i, !d_CFBitVectorGetBitAtIndex(v, range.location + i));
}
DX_FN(CFBitVectorFlipBits);
static void d_CFBitVectorFlipBitAtIndex(struct cf_bits *v, CFIndex i) { d_CFBitVectorFlipBits(v, (CFRange){i, 1}); }
DX_FN(CFBitVectorFlipBitAtIndex);
