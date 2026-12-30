/* Where things are in a binary property list ("bplist00"), which may come
 * from anywhere: every offset and length in it is compared with the bytes
 * there are before it is used. Plain C, so that it can be tried on damaged
 * lists under a sanitizer (tests/foundation/plist_damaged.c). */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

/* The objects are between the 8 bytes "bplist00" and the table of their
 * offsets; the last 32 bytes say where the table is. */
struct binary_list {
    const uint8_t *bytes;
    uint64_t count, top, table;
    unsigned offset_size, ref_size;
};
struct binary_item {
    uint8_t kind; /* the high half of its marker */
    uint8_t low;  /* and the low */
    const uint8_t *data;
    uint64_t count; /* of bytes, of UTF-16 units, or of members (pairs in a dictionary) */
};

static uint64_t binary_list_number(const uint8_t *p, uint64_t n) {
    uint64_t v = 0;
    for (uint64_t i = 0; i < n; i++) v = v << 8 | p[i];
    return v;
}

static bool binary_list_open(struct binary_list *l, const uint8_t *bytes, size_t length) {
    if (length < 8 + 32 || memcmp(bytes, "bplist00", 8)) return false;
    const uint8_t *t = bytes + length - 32;
    *l = (struct binary_list){bytes, binary_list_number(t + 8, 8), binary_list_number(t + 16, 8), binary_list_number(t + 24, 8), t[6], t[7]};
    return l->offset_size && l->ref_size && l->table >= 8 && l->table <= length - 32 &&
           l->count <= (length - 32 - l->table) / l->offset_size && l->top < l->count;
}

/* The object a reference names, or false when it is not all there. */
static bool binary_list_item(const struct binary_list *l, uint64_t ref, struct binary_item *item) {
    if (ref >= l->count) return false;
    const uint64_t at = binary_list_number(l->bytes + l->table + ref * l->offset_size, l->offset_size);
    if (at < 8 || at >= l->table) return false;
    const uint8_t *p = l->bytes + at;
    uint64_t left = l->table - at - 1; /* after the marker */
    *item = (struct binary_item){*p >> 4, *p & 0x0f, p + 1, 0};
    uint64_t each = 1;
    switch (item->kind) {
    case 0x0: return true;
    case 0x1: item->count = 1ull << item->low; return item->low <= 4 && item->count <= left;
    case 0x2: item->count = 1ull << item->low; return (item->low == 2 || item->low == 3) && item->count <= left;
    case 0x3: item->count = 8; return item->low == 3 && left >= 8;
    case 0x8: item->count = item->low + 1u; return item->count <= 8 && item->count <= left;
    case 0x4:
    case 0x5: break;
    case 0x6: each = 2; break;
    case 0xa:
    case 0xc: each = l->ref_size; break;
    case 0xd: each = 2 * l->ref_size; break;
    default: return false;
    }
    item->count = item->low;
    if (item->low == 0x0f) { /* the count is a whole number of its own */
        if (!left || (item->data[0] & 0xf0) != 0x10 || (item->data[0] & 0x0f) > 3) return false;
        const uint64_t size = 1ull << (item->data[0] & 0x0f);
        if (size > left - 1) return false;
        item->count = binary_list_number(item->data + 1, size);
        item->data += 1 + size;
        left -= 1 + size;
    }
    return item->count <= left / each;
}
/* The i'th reference among an item's data. */
static uint64_t binary_list_member(const struct binary_list *l, const struct binary_item *item, uint64_t i) {
    return binary_list_number(item->data + i * l->ref_size, l->ref_size);
}
