#define _GNU_SOURCE
#include <string.h>

#include "cf.h"

static const void *retain_cf(const void *allocator, const void *v) { return d_CFRetain(v); }
static void release_cf(const void *allocator, const void *v) { d_CFRelease(v); }

#define TYPE_CALLBACKS {0, retain_cf, release_cf, d_CFCopyDescription, d_CFEqual}
const struct cf_callbacks d_kCFTypeArrayCallBacks = TYPE_CALLBACKS;
const struct cf_callbacks d_kCFTypeDictionaryValueCallBacks = TYPE_CALLBACKS;
const struct cf_key_callbacks d_kCFTypeDictionaryKeyCallBacks = {TYPE_CALLBACKS, d_CFHash};
static const struct cf_key_callbacks d_kCFTypeSetCallBacks = {TYPE_CALLBACKS, d_CFHash};

static const void *copy_string(const void *allocator, const void *value) {
    return d_CFStringCreateCopy(allocator, value);
}
#define COPY_STRING_CALLBACKS {{0, copy_string, release_cf, d_CFCopyDescription, d_CFEqual}, d_CFHash}
static const struct cf_key_callbacks d_kCFCopyStringDictionaryKeyCallBacks = COPY_STRING_CALLBACKS;
static const struct cf_key_callbacks d_kCFCopyStringSetCallBacks = COPY_STRING_CALLBACKS;
static const struct cf_key_callbacks d_kCFTypeBagCallBacks = {TYPE_CALLBACKS, d_CFHash};
static const struct cf_key_callbacks d_kCFCopyStringBagCallBacks = COPY_STRING_CALLBACKS;

DX_EXPORT("_kCFTypeArrayCallBacks", &d_kCFTypeArrayCallBacks);
DX_EXPORT("_kCFTypeDictionaryValueCallBacks", &d_kCFTypeDictionaryValueCallBacks);
DX_EXPORT("_kCFTypeDictionaryKeyCallBacks", &d_kCFTypeDictionaryKeyCallBacks);
DX_EXPORT("_kCFCopyStringDictionaryKeyCallBacks", &d_kCFCopyStringDictionaryKeyCallBacks);
DX_EXPORT("_kCFTypeSetCallBacks", &d_kCFTypeSetCallBacks);
DX_EXPORT("_kCFCopyStringSetCallBacks", &d_kCFCopyStringSetCallBacks);
DX_EXPORT("_kCFTypeBagCallBacks", &d_kCFTypeBagCallBacks);
DX_EXPORT("_kCFCopyStringBagCallBacks", &d_kCFCopyStringBagCallBacks);

static const void *hold(const struct cf_callbacks *cb, const void *allocator, const void *value) {
    return cb->retain ? cb->retain(allocator, value) : value;
}

static void drop(const struct cf_callbacks *cb, const void *allocator, const void *value) {
    if (cb->release) cb->release(allocator, value);
}

static Boolean matches(const struct cf_callbacks *cb, const void *left, const void *right) {
    return left == right || (cb->equal && cb->equal(left, right));
}

#define FOREIGN(x) ((x) && !cf_is_cf(x))
static const void *ours(const void *object) {
    object = cf_resolve(object);
    return FOREIGN(object) ? cf_objc_collection(object) : object;
}
#define own(x) ((__typeof__(x))ours(x))

struct cf_array {
    struct cf_object base;
    struct cf_callbacks callbacks;
    const void **values;
    CFIndex count;
    size_t capacity;
    Boolean mutable;
};

static void array_destroy(void *object) {
    struct cf_array *a = object;
    for (CFIndex i = 0; i < a->count; i++) drop(&a->callbacks, a->base.allocator, a->values[i]);
    free(a->values);
}
static Boolean array_equal(const void *left, const void *right) {
    const struct cf_array *a = left, *b = right;
    if (a->count != b->count || a->callbacks.equal != b->callbacks.equal) return 0;
    for (CFIndex i = 0; i < a->count; i++)
        if (!matches(&a->callbacks, a->values[i], b->values[i])) return 0;
    return 1;
}
static CFHashCode array_hash(const void *object) {
    const struct cf_array *a = object;
    return a->count;
}
static const struct cf_ops array_ops = {.destroy = array_destroy, .equal = array_equal, .hash = array_hash};
CF_TYPE_ID(CFArray, CF_ARRAY);

static Boolean array_reserve(struct cf_array *a, CFIndex capacity) {
    void *values;
    if (!cf_grow(a->values, &a->capacity, capacity, sizeof *a->values, &values)) return 0;
    a->values = values;
    return 1;
}

static struct cf_array *array_create(const void *allocator, CFIndex capacity,
                                     const struct cf_callbacks *callbacks, Boolean mutable) {
    if (capacity < 0 || (callbacks && callbacks->version != 0)) return NULL;
    struct cf_array *a = cf_alloc(allocator, sizeof *a, CF_ARRAY, &array_ops);
    if (!a) return NULL;
    if (!array_reserve(a, capacity)) { d_CFRelease(a); return NULL; }
    a->mutable = mutable;
    if (callbacks) a->callbacks = *callbacks;
    return a;
}

struct cf_array *d_CFArrayCreate(const void *allocator, const void **values, CFIndex count,
                                 const struct cf_callbacks *callbacks) {
    if (count && !values) return NULL;
    struct cf_array *a = array_create(allocator, count, callbacks, 0);
    if (!a) return NULL;
    for (CFIndex i = 0; i < count; i++) {
        const void *value = hold(&a->callbacks, a->base.allocator, values[i]);
        if (values[i] && !value) { d_CFRelease(a); return NULL; }
        a->values[a->count++] = value;
    }
    return a;
}
DX_FN(CFArrayCreate);

struct cf_array *d_CFArrayCreateMutable(const void *allocator, CFIndex capacity,
                                                const struct cf_callbacks *callbacks) {
    return array_create(allocator, capacity, callbacks, 1);
}
DX_FN(CFArrayCreateMutable);

struct cf_array *d_CFArrayCreateCopy(const void *allocator, const struct cf_array *a) {
    a = own(a);
    if (!a) return NULL;
    /* what cannot change needs no second one */
    if (!a->mutable && cf_allocator(a->base.allocator) == cf_allocator(allocator)) return (struct cf_array *)d_CFRetain(a);
    return d_CFArrayCreate(allocator, a->values, a->count, &a->callbacks);
}
DX_FN(CFArrayCreateCopy);

static struct cf_array *d_CFArrayCreateMutableCopy(const void *allocator, CFIndex capacity,
                                                    const struct cf_array *a) {
    a = own(a);
    if (!a || capacity < 0) return NULL;
    struct cf_array *copy = d_CFArrayCreate(allocator, a->values, a->count, &a->callbacks);
    if (copy && !array_reserve(copy, capacity)) { d_CFRelease(copy); return NULL; }
    if (copy) copy->mutable = 1;
    return copy;
}
DX_FN(CFArrayCreateMutableCopy);

CFIndex d_CFArrayGetCount(const struct cf_array *a) {
    a = own(a);
    return a ? a->count : 0;
}
DX_FN(CFArrayGetCount);

const void *d_CFArrayGetValueAtIndex(const struct cf_array *a, CFIndex index) {
    a = own(a);
    return a && index >= 0 && index < a->count ? a->values[index] : NULL;
}
DX_FN(CFArrayGetValueAtIndex);

static void d_CFArrayGetValues(const struct cf_array *a, CFRange range, const void **values) {
    a = own(a);
    if (a && values && range.length && cf_range_valid(range, a->count))
        memcpy(values, a->values + range.location, range.length * sizeof *values);
}
DX_FN(CFArrayGetValues);

static void d_CFArrayApplyFunction(const struct cf_array *a, CFRange range, void (*apply)(const void *, void *), void *context) {
    a = own(a);
    if (!a || !apply || !cf_range_valid(range, a->count)) return;
    for (CFIndex i = 0; i < range.length; i++) apply(d_CFArrayGetValueAtIndex(a, range.location + i), context);
}
DX_FN(CFArrayApplyFunction);

static Boolean d_CFArrayContainsValue(const struct cf_array *a, CFRange range, const void *value) {
    a = own(a);
    if (!a || !cf_range_valid(range, a->count)) return 0;
    for (CFIndex i = range.location; i < range.location + range.length; i++)
        if (matches(&a->callbacks, a->values[i], value)) return 1;
    return 0;
}
DX_FN(CFArrayContainsValue);

static void d_CFArrayInsertValueAtIndex(struct cf_array *a, CFIndex index, const void *value) {
    if (FOREIGN(a)) { cf_objc_send(a, "insertObject:atIndex:", value, (const void *)index); return; }
    if (!a || !a->mutable || index < 0 || index > a->count || a->count == LONG_MAX ||
        !array_reserve(a, a->count + 1)) return;
    const void *retained = hold(&a->callbacks, a->base.allocator, value);
    if (value && !retained) return;
    memmove(a->values + index + 1, a->values + index, (a->count - index) * sizeof *a->values);
    a->values[index] = retained;
    a->count++;
}
DX_FN(CFArrayInsertValueAtIndex);

static void d_CFArrayExchangeValuesAtIndices(struct cf_array *a, CFIndex first, CFIndex second) {
    if (FOREIGN(a)) { cf_objc_send(a, "exchangeObjectAtIndex:withObjectAtIndex:", (const void *)first, (const void *)second); return; }
    if (!a || !a->mutable || first < 0 || second < 0 || first >= a->count || second >= a->count) return;
    const void *value = a->values[first];
    a->values[first] = a->values[second];
    a->values[second] = value;
}
DX_FN(CFArrayExchangeValuesAtIndices);

void d_CFArrayAppendValue(struct cf_array *a, const void *value) {
    if (FOREIGN(a)) cf_objc_send(a, "addObject:", value, NULL);
    else if (a) d_CFArrayInsertValueAtIndex(a, a->count, value);
}
DX_FN(CFArrayAppendValue);

static void d_CFArrayAppendArray(struct cf_array *a, const struct cf_array *other, CFRange range) {
    if (!a || !cf_range_valid(range, d_CFArrayGetCount(other))) return;
    for (CFIndex i = 0; i < range.length; i++) d_CFArrayAppendValue(a, d_CFArrayGetValueAtIndex(other, range.location + i));
}
DX_FN(CFArrayAppendArray);

static void d_CFArraySetValueAtIndex(struct cf_array *a, CFIndex index, const void *value) {
    if (FOREIGN(a)) {
        if (index == d_CFArrayGetCount(a)) d_CFArrayAppendValue(a, value);
        else cf_objc_send(a, "replaceObjectAtIndex:withObject:", (const void *)index, value);
        return;
    }
    if (!a || !a->mutable || index < 0 || index > a->count) return;
    if (index == a->count) { d_CFArrayAppendValue(a, value); return; }
    const void *retained = hold(&a->callbacks, a->base.allocator, value);
    if (value && !retained) return;
    const void *old = a->values[index];
    a->values[index] = retained;
    drop(&a->callbacks, a->base.allocator, old);
}
DX_FN(CFArraySetValueAtIndex);

void d_CFArrayRemoveValueAtIndex(struct cf_array *a, CFIndex index) {
    if (FOREIGN(a)) { cf_objc_send(a, "removeObjectAtIndex:", (const void *)index, NULL); return; }
    if (!a || !a->mutable || index < 0 || index >= a->count) return;
    const void *old = a->values[index];
    a->count--;
    memmove(a->values + index, a->values + index + 1, (a->count - index) * sizeof *a->values);
    drop(&a->callbacks, a->base.allocator, old);
}
DX_FN(CFArrayRemoveValueAtIndex);

static void d_CFArrayRemoveAllValues(struct cf_array *a) {
    if (FOREIGN(a)) { cf_objc_send(a, "removeAllObjects", NULL, NULL); return; }
    if (a && a->mutable)
        while (a->count) d_CFArrayRemoveValueAtIndex(a, a->count - 1);
}
DX_FN(CFArrayRemoveAllValues);

/* The first or last place of a value in a range, or -1. */
static CFIndex array_find(const struct cf_array *a, CFRange range, const void *value, int step) {
    a = own(a);
    if (!a || !cf_range_valid(range, a->count)) return -1;
    for (CFIndex i = step > 0 ? 0 : range.length - 1; i >= 0 && i < range.length; i += step)
        if (matches(&a->callbacks, a->values[range.location + i], value)) return range.location + i;
    return -1;
}
static CFIndex d_CFArrayGetFirstIndexOfValue(const struct cf_array *a, CFRange range, const void *value) { return array_find(a, range, value, 1); }
DX_FN(CFArrayGetFirstIndexOfValue);
static CFIndex d_CFArrayGetLastIndexOfValue(const struct cf_array *a, CFRange range, const void *value) { return array_find(a, range, value, -1); }
DX_FN(CFArrayGetLastIndexOfValue);
static CFIndex d_CFArrayGetCountOfValue(const struct cf_array *a, CFRange range, const void *value) {
    a = own(a);
    CFIndex n = 0;
    if (!a || !cf_range_valid(range, a->count)) return 0;
    for (CFIndex i = 0; i < range.length; i++) n += matches(&a->callbacks, a->values[range.location + i], value);
    return n;
}
DX_FN(CFArrayGetCountOfValue);

typedef CFIndex (*comparator)(const void *, const void *, void *);
/* Where the value is in a sorted range, or where it would go. */
static CFIndex d_CFArrayBSearchValues(const struct cf_array *a, CFRange range, const void *value, comparator compare, void *context) {
    a = own(a);
    if (!a || !compare || !cf_range_valid(range, a->count)) return 0;
    CFIndex low = range.location, high = range.location + range.length;
    while (low < high) {
        CFIndex middle = low + (high - low) / 2, order = compare(a->values[middle], value, context);
        if (!order) return middle;
        if (order < 0) low = middle + 1;
        else high = middle;
    }
    return low;
}
DX_FN(CFArrayBSearchValues);
struct sorting { comparator compare; void *context; };
static int sort_values(const void *left, const void *right, void *context) {
    const struct sorting *by = context;
    CFIndex order = by->compare(*(const void *const *)left, *(const void *const *)right, by->context);
    return (order > 0) - (order < 0);
}
static void d_CFArraySortValues(struct cf_array *a, CFRange range, comparator compare, void *context) {
    if (FOREIGN(a)) {
        struct cf_array *all = d_CFArrayCreateMutableCopy(NULL, 0, a);
        d_CFArraySortValues(all, range, compare, context);
        for (CFIndex i = 0; all && cf_range_valid(range, all->count) && i < range.length; i++)
            d_CFArraySetValueAtIndex(a, range.location + i, all->values[range.location + i]);
        if (all) d_CFRelease(all);
        return;
    }
    if (!a || !a->mutable || !compare || !cf_range_valid(range, a->count) || range.length < 2) return;
    struct sorting by = {compare, context};
    qsort_r(a->values + range.location, (size_t)range.length, sizeof *a->values, sort_values, &by);
}
DX_FN(CFArraySortValues);
static void d_CFArrayReplaceValues(struct cf_array *a, CFRange range, const void **values, CFIndex count) {
    if (FOREIGN(a)) {
        if (count < 0 || (count && !values) || !cf_range_valid(range, d_CFArrayGetCount(a))) return;
        for (CFIndex i = range.length; i--;) d_CFArrayRemoveValueAtIndex(a, range.location + i);
        for (CFIndex i = 0; i < count; i++) d_CFArrayInsertValueAtIndex(a, range.location + i, values[i]);
        return;
    }
    if (!a || !a->mutable || count < 0 || (count && !values) || !cf_range_valid(range, a->count)) return;
    CFIndex after = a->count - range.location - range.length;
    const void **old = malloc((size_t)range.length * sizeof *old + 1);
    if (!old || !array_reserve(a, a->count - range.length + count)) { free(old); return; }
    memcpy(old, a->values + range.location, (size_t)range.length * sizeof *old);
    memmove(a->values + range.location + count, a->values + range.location + range.length, (size_t)after * sizeof *old);
    for (CFIndex i = 0; i < count; i++) a->values[range.location + i] = hold(&a->callbacks, a->base.allocator, values[i]);
    a->count = range.location + count + after;
    for (CFIndex i = 0; i < range.length; i++) drop(&a->callbacks, a->base.allocator, old[i]);
    free(old);
}
DX_FN(CFArrayReplaceValues);

/* Dictionaries and sets keep their entries in a compact array (cheap to
 * enumerate and copy) plus, once they grow past a handful of entries, an
 * open-addressing index of entry numbers keyed by hash. */
struct cf_entry {
    const void *key, *value;
    CFHashCode hash;
};
struct cf_dict {
    struct cf_object base;
    struct cf_key_callbacks keys;
    struct cf_callbacks values;
    struct cf_entry *entries;
    CFIndex count;
    size_t capacity;
    Boolean mutable;
    uint32_t *slots; /* 0 empty, SLOT_DEAD deleted, else entry index + 1 */
    size_t nslots, nused;
};
#define SLOT_DEAD 0xffffffffu
#define INDEX_THRESHOLD 8

static CFHashCode key_hash(const struct cf_dict *d, const void *key) {
    return d->keys.hash ? d->keys.hash(key) : (CFHashCode)(uintptr_t)key >> 3;
}
static size_t slot_for(CFHashCode h, size_t nslots) {
    return (size_t)((h * 0x9E3779B97F4A7C15ULL) >> 32) & (nslots - 1);
}
static void index_rebuild(struct cf_dict *d, size_t nslots) {
    free(d->slots);
    d->slots = calloc(nslots, sizeof *d->slots);
    d->nslots = d->slots ? nslots : 0;
    d->nused = 0;
    if (!d->slots) return;
    for (CFIndex i = 0; i < d->count; i++) {
        size_t s = slot_for(d->entries[i].hash, nslots);
        while (d->slots[s]) s = (s + 1) & (nslots - 1);
        d->slots[s] = (uint32_t)i + 1;
        d->nused++;
    }
}
/* Called after appending entry `i`. */
static void index_add(struct cf_dict *d, CFIndex i) {
    if (!d->slots) {
        if (d->count > INDEX_THRESHOLD) index_rebuild(d, 64);
        return;
    }
    if ((d->nused + 1) * 4 > d->nslots * 3) {
        size_t n = d->nslots;
        while ((size_t)d->count * 2 >= n) n *= 2;
        index_rebuild(d, n);
        return;
    }
    size_t s = slot_for(d->entries[i].hash, d->nslots);
    while (d->slots[s] && d->slots[s] != SLOT_DEAD) s = (s + 1) & (d->nslots - 1);
    if (!d->slots[s]) d->nused++;
    d->slots[s] = (uint32_t)i + 1;
}
/* The slot currently holding entry number `i`. */
static size_t index_slot_of(const struct cf_dict *d, CFIndex i) {
    size_t s = slot_for(d->entries[i].hash, d->nslots);
    while (d->slots[s] != (uint32_t)i + 1) s = (s + 1) & (d->nslots - 1);
    return s;
}

static CFIndex dict_find(const struct cf_dict *d, const void *key) {
    if (!d->slots) {
        for (CFIndex i = 0; i < d->count; i++)
            if (matches(&d->keys.value, d->entries[i].key, key)) return i;
        return -1;
    }
    CFHashCode h = key_hash(d, key);
    size_t s = slot_for(h, d->nslots);
    for (uint32_t v; (v = d->slots[s]); s = (s + 1) & (d->nslots - 1)) {
        if (v == SLOT_DEAD) continue;
        const struct cf_entry *e = &d->entries[v - 1];
        if (e->hash == h && matches(&d->keys.value, e->key, key)) return (CFIndex)v - 1;
    }
    return -1;
}
static void dict_drop(struct cf_dict *d, struct cf_entry entry) {
    drop(&d->keys.value, d->base.allocator, entry.key);
    drop(&d->values, d->base.allocator, entry.value);
}
static void dict_destroy(void *object) {
    struct cf_dict *d = object;
    for (CFIndex i = 0; i < d->count; i++) dict_drop(d, d->entries[i]);
    free(d->entries);
    free(d->slots);
}
static Boolean dict_equal(const void *left, const void *right) {
    const struct cf_dict *a = left, *b = right;
    if (a->count != b->count || a->keys.value.equal != b->keys.value.equal ||
        a->values.equal != b->values.equal) return 0;
    for (CFIndex i = 0; i < a->count; i++) {
        CFIndex j = dict_find(b, a->entries[i].key);
        if (j < 0 || !matches(&a->values, a->entries[i].value, b->entries[j].value)) return 0;
    }
    return 1;
}
static CFHashCode dict_hash(const void *object) {
    const struct cf_dict *d = object;
    return d->count;
}
static const struct cf_ops dict_ops = {.destroy = dict_destroy, .equal = dict_equal, .hash = dict_hash};
CF_TYPE_ID(CFDictionary, CF_DICTIONARY);
CF_TYPE_ID(CFSet, CF_SET);

static Boolean dict_reserve(struct cf_dict *d, CFIndex capacity) {
    void *entries;
    if (!cf_grow(d->entries, &d->capacity, capacity, sizeof *d->entries, &entries)) return 0;
    d->entries = entries;
    return 1;
}

static struct cf_dict *dict_create(const void *allocator, CFIndex capacity, CFTypeID type,
                                   const struct cf_key_callbacks *keys, const struct cf_callbacks *values,
                                   Boolean mutable) {
    if (capacity < 0 || (keys && keys->value.version) || (values && values->version)) return NULL;
    struct cf_dict *d = cf_alloc(allocator, sizeof *d, type, &dict_ops);
    if (!d) return NULL;
    if (!dict_reserve(d, capacity)) { d_CFRelease(d); return NULL; }
    d->mutable = mutable;
    if (keys) d->keys = *keys;
    if (values) d->values = *values;
    return d;
}

static Boolean dict_insert(struct cf_dict *d, CFIndex index, const void *key, const void *value) {
    if (index < 0 && (d->count == LONG_MAX || !dict_reserve(d, d->count + 1))) return 0;
    const void *held_value = hold(&d->values, d->base.allocator, value);
    if (value && !held_value) return 0;
    if (index >= 0) {
        const void *old = d->entries[index].value;
        d->entries[index].value = held_value;
        drop(&d->values, d->base.allocator, old);
    } else {
        const void *held_key = hold(&d->keys.value, d->base.allocator, key);
        if (key && !held_key) {
            drop(&d->values, d->base.allocator, held_value);
            return 0;
        }
        d->entries[d->count++] = (struct cf_entry){held_key, held_value, key_hash(d, key)};
        index_add(d, d->count - 1);
    }
    return 1;
}

struct cf_dict *d_CFDictionaryCreate(const void *allocator, const void **keys, const void **values,
                                      CFIndex count, const struct cf_key_callbacks *key_callbacks,
                                      const struct cf_callbacks *value_callbacks) {
    if (count && (!keys || !values)) return NULL;
    struct cf_dict *d = dict_create(allocator, count, CF_DICTIONARY, key_callbacks, value_callbacks, 0);
    if (!d) return NULL;
    for (CFIndex i = 0; i < count; i++) {
        if (!dict_insert(d, dict_find(d, keys[i]), keys[i], values[i])) {
            d_CFRelease(d);
            return NULL;
        }
    }
    return d;
}
DX_FN(CFDictionaryCreate);

struct cf_dict *d_CFDictionaryCreateMutable(const void *allocator, CFIndex capacity,
                                              const struct cf_key_callbacks *keys, const struct cf_callbacks *values) {
    return dict_create(allocator, capacity, CF_DICTIONARY, keys, values, 1);
}
DX_FN(CFDictionaryCreateMutable);

static struct cf_dict *dict_copy(const void *allocator, CFIndex capacity, const struct cf_dict *d,
                                 Boolean mutable) {
    if (!d || capacity < 0) return NULL;
    if (!mutable && !d->mutable && cf_allocator(d->base.allocator) == cf_allocator(allocator)) return (struct cf_dict *)d_CFRetain(d);
    struct cf_dict *copy = dict_create(allocator, d->count > capacity ? d->count : capacity,
                                       d->base.type, &d->keys, &d->values, mutable);
    if (!copy) return NULL;
    for (CFIndex i = 0; i < d->count; i++) {
        if (!dict_insert(copy, -1, d->entries[i].key, d->entries[i].value)) {
            d_CFRelease(copy);
            return NULL;
        }
    }
    return copy;
}

struct cf_dict *d_CFDictionaryCreateCopy(const void *allocator, const struct cf_dict *d) {
    return dict_copy(allocator, 0, own(d), 0);
}
DX_FN(CFDictionaryCreateCopy);

struct cf_dict *d_CFDictionaryCreateMutableCopy(const void *allocator, CFIndex capacity,
                                                         const struct cf_dict *d) {
    return dict_copy(allocator, capacity, own(d), 1);
}
DX_FN(CFDictionaryCreateMutableCopy);

CFIndex d_CFDictionaryGetCount(const struct cf_dict *d) {
    d = own(d);
    return d ? d->count : 0;
}
DX_FN(CFDictionaryGetCount);

const void *d_CFDictionaryGetValue(const struct cf_dict *d, const void *key) {
    d = own(d);
    CFIndex i = d ? dict_find(d, key) : -1;
    return i >= 0 ? d->entries[i].value : NULL;
}
DX_FN(CFDictionaryGetValue);

static Boolean d_CFDictionaryGetValueIfPresent(const struct cf_dict *d, const void *key, const void **out) {
    d = own(d);
    CFIndex i = d ? dict_find(d, key) : -1;
    if (i >= 0 && out) *out = d->entries[i].value;
    return i >= 0;
}
DX_FN(CFDictionaryGetValueIfPresent);

static Boolean d_CFDictionaryContainsKey(const struct cf_dict *d, const void *key) {
    d = own(d);
    return d && dict_find(d, key) >= 0;
}
DX_FN(CFDictionaryContainsKey);

void d_CFDictionaryGetKeysAndValues(const struct cf_dict *d, const void **keys, const void **values) {
    d = own(d);
    if (!d) return;
    for (CFIndex i = 0; i < d->count; i++) {
        if (keys) keys[i] = d->entries[i].key;
        if (values) values[i] = d->entries[i].value;
    }
}
DX_FN(CFDictionaryGetKeysAndValues);

static void d_CFDictionaryApplyFunction(const struct cf_dict *d, void (*apply)(const void *, const void *, void *), void *context) {
    CFIndex n = d ? d_CFDictionaryGetCount(d) : 0;
    const void **pairs = n > 0 ? malloc(2 * n * sizeof *pairs) : NULL;
    if (!pairs) return;
    d_CFDictionaryGetKeysAndValues(d, pairs, pairs + n);
    for (CFIndex i = 0; i < n; i++) apply(pairs[i], pairs[n + i], context);
    free(pairs);
}
DX_FN(CFDictionaryApplyFunction);

void d_CFDictionarySetValue(struct cf_dict *d, const void *key, const void *value) {
    if (FOREIGN(d)) { cf_objc_send(d, "setObject:forKey:", value, key); return; }
    if (d && d->mutable) dict_insert(d, dict_find(d, key), key, value);
}
DX_FN(CFDictionarySetValue);

static void d_CFDictionaryAddValue(struct cf_dict *d, const void *key, const void *value) {
    if (FOREIGN(d)) {
        if (!d_CFDictionaryContainsKey(d, key)) cf_objc_send(d, "setObject:forKey:", value, key);
        return;
    }
    if (d && d->mutable && dict_find(d, key) < 0) dict_insert(d, -1, key, value);
}
DX_FN(CFDictionaryAddValue);

static void d_CFDictionaryReplaceValue(struct cf_dict *d, const void *key, const void *value) {
    if (FOREIGN(d)) {
        if (d_CFDictionaryContainsKey(d, key)) cf_objc_send(d, "setObject:forKey:", value, key);
        return;
    }
    if (!d || !d->mutable) return;
    CFIndex i = dict_find(d, key);
    if (i >= 0) dict_insert(d, i, key, value);
}
DX_FN(CFDictionaryReplaceValue);

void d_CFDictionaryRemoveValue(struct cf_dict *d, const void *key) {
    if (FOREIGN(d)) { cf_objc_send(d, cf_objc_responds(d, "objectForKey:") ? "removeObjectForKey:" : "removeObject:", key, NULL); return; }
    if (!d || !d->mutable) return;
    CFIndex i = dict_find(d, key);
    if (i < 0) return;
    struct cf_entry old = d->entries[i];
    CFIndex last = d->count - 1;
    if (d->slots) {
        /* retire the removed entry's slot, then renumber the entry that
         * moves into its place */
        d->slots[index_slot_of(d, i)] = SLOT_DEAD;
        if (i != last) d->slots[index_slot_of(d, last)] = (uint32_t)i + 1;
    }
    d->entries[i] = d->entries[last];
    d->count = last;
    dict_drop(d, old);
}
DX_FN(CFDictionaryRemoveValue);

static void d_CFDictionaryRemoveAllValues(struct cf_dict *d) {
    if (FOREIGN(d)) { cf_objc_send(d, "removeAllObjects", NULL, NULL); return; }
    if (!d || !d->mutable) return;
    CFIndex n = d->count;
    struct cf_entry *old = d->entries;
    d->entries = NULL;
    d->count = 0;
    d->capacity = 0;
    free(d->slots);
    d->slots = NULL;
    d->nslots = d->nused = 0;
    for (CFIndex i = 0; i < n; i++) dict_drop(d, old[i]);
    free(old);
}
DX_FN(CFDictionaryRemoveAllValues);

static struct cf_dict *d_CFSetCreate(const void *allocator, const void **values, CFIndex count,
                                     const struct cf_key_callbacks *callbacks) {
    if (count && !values) return NULL;
    struct cf_dict *set = dict_create(allocator, count, CF_SET, callbacks, NULL, 0);
    if (!set) return NULL;
    for (CFIndex i = 0; i < count; i++) {
        if (dict_find(set, values[i]) < 0 && !dict_insert(set, -1, values[i], NULL)) {
            d_CFRelease(set);
            return NULL;
        }
    }
    return set;
}
DX_FN(CFSetCreate);

static struct cf_dict *d_CFSetCreateMutable(const void *allocator, CFIndex capacity,
                                            const struct cf_key_callbacks *callbacks) {
    return dict_create(allocator, capacity, CF_SET, callbacks, NULL, 1);
}
DX_FN(CFSetCreateMutable);

static struct cf_dict *d_CFSetCreateCopy(const void *allocator, const struct cf_dict *set) {
    return dict_copy(allocator, 0, own(set), 0);
}
DX_FN(CFSetCreateCopy);

DX_EXPORT("_CFSetGetCount", d_CFDictionaryGetCount);
DX_EXPORT("_CFSetContainsValue", d_CFDictionaryContainsKey);
DX_EXPORT("_CFSetRemoveValue", d_CFDictionaryRemoveValue);
DX_EXPORT("_CFSetRemoveAllValues", d_CFDictionaryRemoveAllValues);

static void d_CFSetAddValue(struct cf_dict *set, const void *value) {
    if (FOREIGN(set)) {
        if (!d_CFDictionaryContainsKey(set, value)) cf_objc_send(set, "addObject:", value, NULL);
        return;
    }
    d_CFDictionaryAddValue(set, value, NULL);
}
DX_FN(CFSetAddValue);

static const void *d_CFSetGetValue(const struct cf_dict *set, const void *value) {
    set = own(set);
    CFIndex i = set ? dict_find(set, value) : -1;
    return i >= 0 ? set->entries[i].key : NULL;
}
DX_FN(CFSetGetValue);

static void d_CFSetGetValues(const struct cf_dict *set, const void **values) {
    d_CFDictionaryGetKeysAndValues(set, values, NULL);
}
DX_FN(CFSetGetValues);
static void d_CFSetApplyFunction(const struct cf_dict *set, void (*apply)(const void *, void *), void *context) {
    CFIndex count = d_CFDictionaryGetCount(set);
    const void **values = count > 0 && apply ? malloc((size_t)count * sizeof *values) : NULL;
    if (!values) return;
    d_CFDictionaryGetKeysAndValues(set, values, NULL);
    for (CFIndex i = 0; i < count; i++) apply(values[i], context);
    free(values);
}
DX_FN(CFSetApplyFunction);

static struct cf_dict *d_CFSetCreateMutableCopy(const void *allocator, CFIndex capacity, const struct cf_dict *set) {
    return dict_copy(allocator, capacity, own(set), 1);
}
DX_FN(CFSetCreateMutableCopy);
static Boolean d_CFSetGetValueIfPresent(const struct cf_dict *set, const void *value, const void **out) {
    set = own(set);
    CFIndex i = set ? dict_find(set, value) : -1;
    if (i >= 0 && out) *out = set->entries[i].key;
    return i >= 0;
}
DX_FN(CFSetGetValueIfPresent);
/* The value takes the place of the equal one. Its hash is the same. */
static void replace_key(struct cf_dict *d, CFIndex i, const void *key) {
    const void *held = hold(&d->keys.value, d->base.allocator, key), *old = d->entries[i].key;
    d->entries[i].key = held;
    drop(&d->keys.value, d->base.allocator, old);
}
static void d_CFSetReplaceValue(struct cf_dict *set, const void *value) {
    if (FOREIGN(set)) {
        if (!d_CFDictionaryContainsKey(set, value)) return;
        cf_objc_send(set, "removeObject:", value, NULL);
        cf_objc_send(set, "addObject:", value, NULL);
        return;
    }
    CFIndex i = set && set->mutable ? dict_find(set, value) : -1;
    if (i >= 0) replace_key(set, i, value);
}
DX_FN(CFSetReplaceValue);
static void d_CFSetSetValue(struct cf_dict *set, const void *value) {
    if (FOREIGN(set)) {
        if (d_CFDictionaryContainsKey(set, value)) cf_objc_send(set, "removeObject:", value, NULL);
        cf_objc_send(set, "addObject:", value, NULL);
        return;
    }
    if (!set || !set->mutable) return;
    if (dict_find(set, value) >= 0) d_CFSetReplaceValue(set, value);
    else dict_insert(set, -1, value, NULL);
}
DX_FN(CFSetSetValue);
static CFIndex d_CFDictionaryGetCountOfKey(const struct cf_dict *d, const void *key) { return d_CFDictionaryContainsKey(d, key); }
DX_FN(CFDictionaryGetCountOfKey);
DX_EXPORT("_CFSetGetCountOfValue", d_CFDictionaryGetCountOfKey);
static CFIndex d_CFDictionaryGetCountOfValue(const struct cf_dict *d, const void *value) {
    d = own(d);
    CFIndex n = 0;
    for (CFIndex i = 0; d && i < d->count; i++) n += matches(&d->values, d->entries[i].value, value);
    return n;
}
DX_FN(CFDictionaryGetCountOfValue);
static Boolean d_CFDictionaryContainsValue(const struct cf_dict *d, const void *value) { return d_CFDictionaryGetCountOfValue(d, value) > 0; }
DX_FN(CFDictionaryContainsValue);

/* ---- CFBag: a set that counts ---------------------------------------------
 * Each distinct value is an entry whose value is how often it is in. */

#define TIMES(entry) ((uintptr_t)(entry).value)
static struct cf_dict *d_CFBagCreateMutable(const void *allocator, CFIndex capacity, const struct cf_key_callbacks *callbacks) {
    return dict_create(allocator, capacity, CF_BAG, callbacks, NULL, 1);
}
DX_FN(CFBagCreateMutable);
static void d_CFBagAddValue(struct cf_dict *bag, const void *value) {
    if (!bag || !bag->mutable) return;
    CFIndex i = dict_find(bag, value);
    if (i >= 0) bag->entries[i].value = (const void *)(TIMES(bag->entries[i]) + 1);
    else dict_insert(bag, -1, value, (const void *)1);
}
DX_FN(CFBagAddValue);
static struct cf_dict *d_CFBagCreate(const void *allocator, const void **values, CFIndex count, const struct cf_key_callbacks *callbacks) {
    if (count && !values) return NULL;
    struct cf_dict *bag = d_CFBagCreateMutable(allocator, count, callbacks);
    if (!bag) return NULL;
    for (CFIndex i = 0; i < count; i++) d_CFBagAddValue(bag, values[i]);
    bag->mutable = 0;
    return bag;
}
DX_FN(CFBagCreate);
static struct cf_dict *d_CFBagCreateCopy(const void *allocator, const struct cf_dict *bag) { return dict_copy(allocator, 0, bag, 0); }
DX_FN(CFBagCreateCopy);
DX_EXPORT("_CFBagCreateMutableCopy", d_CFSetCreateMutableCopy);
DX_EXPORT("_CFBagContainsValue", d_CFDictionaryContainsKey);
DX_EXPORT("_CFBagGetValue", d_CFSetGetValue);
DX_EXPORT("_CFBagGetValueIfPresent", d_CFSetGetValueIfPresent);
DX_EXPORT("_CFBagReplaceValue", d_CFSetReplaceValue);
DX_EXPORT("_CFBagRemoveAllValues", d_CFDictionaryRemoveAllValues);
static CFIndex d_CFBagGetCount(const struct cf_dict *bag) {
    CFIndex n = 0;
    for (CFIndex i = 0; bag && i < bag->count; i++) n += (CFIndex)TIMES(bag->entries[i]);
    return n;
}
DX_FN(CFBagGetCount);
static CFIndex d_CFBagGetCountOfValue(const struct cf_dict *bag, const void *value) {
    CFIndex i = bag ? dict_find(bag, value) : -1;
    return i >= 0 ? (CFIndex)TIMES(bag->entries[i]) : 0;
}
DX_FN(CFBagGetCountOfValue);
static void d_CFBagGetValues(const struct cf_dict *bag, const void **values) {
    for (CFIndex i = 0; bag && values && i < bag->count; i++)
        for (uintptr_t k = 0; k < TIMES(bag->entries[i]); k++) *values++ = bag->entries[i].key;
}
DX_FN(CFBagGetValues);
static void d_CFBagApplyFunction(const struct cf_dict *bag, void (*apply)(const void *, void *), void *context) {
    CFIndex count = d_CFBagGetCount(bag);
    const void **values = count > 0 && apply ? malloc((size_t)count * sizeof *values) : NULL;
    if (!values) return;
    d_CFBagGetValues(bag, values);
    for (CFIndex i = 0; i < count; i++) apply(values[i], context);
    free(values);
}
DX_FN(CFBagApplyFunction);
static void d_CFBagRemoveValue(struct cf_dict *bag, const void *value) {
    CFIndex i = bag && bag->mutable ? dict_find(bag, value) : -1;
    if (i < 0) return;
    if (TIMES(bag->entries[i]) > 1) bag->entries[i].value = (const void *)(TIMES(bag->entries[i]) - 1);
    else d_CFDictionaryRemoveValue(bag, value);
}
DX_FN(CFBagRemoveValue);
static void d_CFBagSetValue(struct cf_dict *bag, const void *value) {
    if (!bag || !bag->mutable) return;
    if (dict_find(bag, value) >= 0) d_CFSetReplaceValue(bag, value);
    else d_CFBagAddValue(bag, value);
}
DX_FN(CFBagSetValue);

/* The shared empty collections the compiler references for `@[]` and `@{}`
 * literals. The symbols are `id` variables pointing at the objects: clang
 * loads them, it does not take their address. */
static struct cf_array empty_array = {.base = CF_STATIC(CF_ARRAY, &array_ops)};
static struct cf_dict empty_dict = {.base = CF_STATIC(CF_DICTIONARY, &dict_ops)};
static void *empty_array_ref = &empty_array, *empty_dict_ref = &empty_dict;
DX_EXPORT("___NSArray0__", &empty_array_ref);
DX_EXPORT("___NSDictionary0__", &empty_dict_ref);
/* The objects themselves (Swift's empty-collection bridging). */
DX_EXPORT("___NSArray0__struct", &empty_array);
DX_EXPORT("___NSDictionary0__struct", &empty_dict);
__attribute__((constructor)) static void empty_collections_init(void) {
    empty_array.callbacks = d_kCFTypeArrayCallBacks;
    empty_dict.keys = d_kCFTypeDictionaryKeyCallBacks;
    empty_dict.values = d_kCFTypeDictionaryValueCallBacks;
}

/* ---- CFBinaryHeap: the least value first --------------------------------- */

struct heap_callbacks {
    CFIndex version;
    const void *(*retain)(const void *allocator, const void *value);
    void (*release)(const void *allocator, const void *value);
    const void *(*describe)(const void *value);
    CFIndex (*compare)(const void *left, const void *right, void *info);
};
struct heap_context { CFIndex version; void *info; };
struct cf_heap {
    struct cf_object base;
    struct heap_callbacks callbacks;
    void *info;
    const void **values;
    CFIndex count;
    size_t capacity;
};
static Boolean heap_before(const struct cf_heap *h, const void *left, const void *right) {
    return h->callbacks.compare ? h->callbacks.compare(left, right, h->info) < 0 : left < right;
}
static void d_CFBinaryHeapRemoveAllValues(struct cf_heap *h) {
    while (h->count) {
        const void *value = h->values[--h->count];
        if (h->callbacks.release) h->callbacks.release(h->base.allocator, value);
    }
}
DX_FN(CFBinaryHeapRemoveAllValues);
static void heap_destroy(void *object) {
    d_CFBinaryHeapRemoveAllValues(object);
    free(((struct cf_heap *)object)->values);
}
static const struct cf_ops heap_ops = {.destroy = heap_destroy};
CF_TYPE_ID(CFBinaryHeap, CF_BINARY_HEAP);
static struct cf_heap *d_CFBinaryHeapCreate(const void *allocator, CFIndex capacity, const struct heap_callbacks *callbacks,
                                            const struct heap_context *context) {
    struct cf_heap *h = cf_alloc(allocator, sizeof *h, CF_BINARY_HEAP, &heap_ops);
    if (!h) return NULL;
    if (callbacks) h->callbacks = *callbacks;
    if (context) h->info = context->info;
    return h;
}
DX_FN(CFBinaryHeapCreate);
static CFIndex d_CFBinaryHeapGetCount(const struct cf_heap *h) { return h->count; }
DX_FN(CFBinaryHeapGetCount);
static void d_CFBinaryHeapAddValue(struct cf_heap *h, const void *value) {
    void *values;
    if (!cf_grow(h->values, &h->capacity, h->count + 1, sizeof *h->values, &values)) return;
    h->values = values;
    if (h->callbacks.retain) value = h->callbacks.retain(h->base.allocator, value);
    CFIndex i = h->count++;
    for (; i && heap_before(h, value, h->values[(i - 1) / 2]); i = (i - 1) / 2) h->values[i] = h->values[(i - 1) / 2];
    h->values[i] = value;
}
DX_FN(CFBinaryHeapAddValue);
static const void *d_CFBinaryHeapGetMinimum(const struct cf_heap *h) { return h->count ? h->values[0] : NULL; }
DX_FN(CFBinaryHeapGetMinimum);
static Boolean d_CFBinaryHeapGetMinimumIfPresent(const struct cf_heap *h, const void **value) {
    if (h->count && value) *value = h->values[0];
    return h->count != 0;
}
DX_FN(CFBinaryHeapGetMinimumIfPresent);
static void d_CFBinaryHeapRemoveMinimumValue(struct cf_heap *h) {
    if (!h->count) return;
    const void *least = h->values[0], *last = h->values[--h->count];
    CFIndex i = 0;
    for (CFIndex child; (child = 2 * i + 1) < h->count; i = child) {
        if (child + 1 < h->count && heap_before(h, h->values[child + 1], h->values[child])) child++;
        if (!heap_before(h, h->values[child], last)) break;
        h->values[i] = h->values[child];
    }
    h->values[i] = last;
    if (h->callbacks.release) h->callbacks.release(h->base.allocator, least);
}
DX_FN(CFBinaryHeapRemoveMinimumValue);
static struct cf_heap *d_CFBinaryHeapCreateCopy(const void *allocator, CFIndex capacity, const struct cf_heap *from) {
    struct heap_context context = {0, from ? from->info : NULL};
    struct cf_heap *h = from ? d_CFBinaryHeapCreate(allocator, capacity, &from->callbacks, &context) : NULL;
    for (CFIndex i = 0; h && i < from->count; i++) d_CFBinaryHeapAddValue(h, from->values[i]);
    return h;
}
DX_FN(CFBinaryHeapCreateCopy);
static CFIndex d_CFBinaryHeapGetCountOfValue(const struct cf_heap *h, const void *value) {
    CFIndex n = 0;
    for (CFIndex i = 0; i < h->count; i++)
        n += h->callbacks.compare ? !h->callbacks.compare(h->values[i], value, h->info) : h->values[i] == value;
    return n;
}
DX_FN(CFBinaryHeapGetCountOfValue);
static Boolean d_CFBinaryHeapContainsValue(const struct cf_heap *h, const void *value) { return d_CFBinaryHeapGetCountOfValue(h, value) > 0; }
DX_FN(CFBinaryHeapContainsValue);
static int heap_order(const void *left, const void *right, void *context) {
    const void *a = *(const void *const *)left, *b = *(const void *const *)right;
    return heap_before(context, b, a) - heap_before(context, a, b);
}
/* From the least to the greatest. */
static void d_CFBinaryHeapGetValues(struct cf_heap *h, const void **values) {
    if (!h->count || !values) return;
    memcpy(values, h->values, (size_t)h->count * sizeof *values);
    qsort_r(values, (size_t)h->count, sizeof *values, heap_order, h);
}
DX_FN(CFBinaryHeapGetValues);
static void d_CFBinaryHeapApplyFunction(struct cf_heap *h, void (*apply)(const void *, void *), void *context) {
    CFIndex count = h->count;
    const void **values = count && apply ? malloc((size_t)count * sizeof *values) : NULL;
    if (!values) return;
    d_CFBinaryHeapGetValues(h, values);
    for (CFIndex i = 0; i < count; i++) apply(values[i], context);
    free(values);
}
DX_FN(CFBinaryHeapApplyFunction);
static CFIndex compare_strings(const void *left, const void *right, void *info) { return d_CFStringCompare(left, right, 0); }
static const struct heap_callbacks d_kCFStringBinaryHeapCallBacks = {
    0, retain_cf, release_cf, (const void *(*)(const void *))d_CFCopyDescription, compare_strings};
DX_EXPORT("_kCFStringBinaryHeapCallBacks", &d_kCFStringBinaryHeapCallBacks);
