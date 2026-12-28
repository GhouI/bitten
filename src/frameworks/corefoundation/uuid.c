/* CFUUID. */
#define _GNU_SOURCE
#include <errno.h>
#include <string.h>
#include <sys/random.h>

#include "cf_internal.h"

struct cf_uuid {
    struct cf_object base;
    uint8_t bytes[16];
};
static Boolean uuid_equal(const void *left, const void *right) {
    const struct cf_uuid *a = left, *b = right;
    return !memcmp(a->bytes, b->bytes, sizeof a->bytes);
}
static CFHashCode uuid_hash(const void *object) {
    const struct cf_uuid *u = object;
    return cf_hash_bytes(u->bytes, sizeof u->bytes);
}
static const struct cf_ops uuid_ops = {.equal = uuid_equal, .hash = uuid_hash};
CF_TYPE_ID(CFUUID, CF_UUID);

static struct cf_uuid *d_CFUUIDCreate(const void *allocator) {
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (!u) return NULL;
    size_t filled = 0;
    while (filled < sizeof u->bytes) {
        ssize_t n = getrandom(u->bytes + filled, sizeof u->bytes - filled, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { d_CFRelease(u); return NULL; }
        filled += n;
    }
    u->bytes[6] = (u->bytes[6] & 0xf) | 0x40;
    u->bytes[8] = (u->bytes[8] & 0x3f) | 0x80;
    return u;
}
DX_FN(CFUUIDCreate);

const char cf_hex[] = "0123456789ABCDEF";

int cf_hex_value(unsigned char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if ((c | 32) >= 'a' && (c | 32) <= 'f') return (c | 32) - 'a' + 10;
    return -1;
}

static struct cf_string *d_CFUUIDCreateString(const void *allocator, const struct cf_uuid *u) {
    if (!u) return NULL;
    char text[37], *p = text;
    for (size_t i = 0; i < sizeof u->bytes; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10) *p++ = '-';
        *p++ = cf_hex[u->bytes[i] >> 4];
        *p++ = cf_hex[u->bytes[i] & 15];
    }
    *p = 0;
    return d_CFStringCreateWithCString(allocator, text, CF_ASCII);
}
DX_FN(CFUUIDCreateString);

static struct cf_uuid *d_CFUUIDCreateFromString(const void *allocator, const struct cf_string *s) {
    s = CF_STR(s);
    const char *p = d_CFStringGetCStringPtr(s, CF_ASCII);
    if (!p || strlen(p) != 36) return NULL;
    uint8_t bytes[16];
    for (size_t i = 0; i < sizeof bytes; i++) {
        if ((i == 4 || i == 6 || i == 8 || i == 10) && *p++ != '-') return NULL;
        int hi = cf_hex_value(*p++), lo = cf_hex_value(*p++);
        if (hi < 0 || lo < 0) return NULL;
        bytes[i] = (hi << 4) | lo;
    }
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (u) memcpy(u->bytes, bytes, sizeof bytes);
    return u;
}
DX_FN(CFUUIDCreateFromString);

typedef struct {
    uint8_t byte0, byte1, byte2, byte3, byte4, byte5, byte6, byte7;
    uint8_t byte8, byte9, byte10, byte11, byte12, byte13, byte14, byte15;
} CFUUIDBytes;

static struct cf_uuid *uuid_from_bytes(const void *allocator, const uint8_t bytes[16]) {
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (u) memcpy(u->bytes, bytes, sizeof u->bytes);
    return u;
}

static struct cf_uuid *d_CFUUIDCreateFromUUIDBytes(const void *allocator, CFUUIDBytes bytes) {
    uint8_t raw[16];
    memcpy(raw, &bytes, sizeof raw);
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDCreateFromUUIDBytes);

static struct cf_uuid *d_CFUUIDCreateWithBytes(const void *allocator,
    uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5, uint8_t b6, uint8_t b7,
    uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11, uint8_t b12, uint8_t b13, uint8_t b14, uint8_t b15) {
    const uint8_t raw[16] = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDCreateWithBytes);

static CFUUIDBytes d_CFUUIDGetUUIDBytes(const struct cf_uuid *u) {
    CFUUIDBytes out;
    memset(&out, 0, sizeof out);
    if (u) memcpy(&out, u->bytes, 16);
    return out;
}
DX_FN(CFUUIDGetUUIDBytes);

static struct cf_uuid *d_CFUUIDGetConstantUUIDWithBytes(const void *allocator,
    uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5, uint8_t b6, uint8_t b7,
    uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11, uint8_t b12, uint8_t b13, uint8_t b14, uint8_t b15) {
    const uint8_t raw[16] = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDGetConstantUUIDWithBytes);
