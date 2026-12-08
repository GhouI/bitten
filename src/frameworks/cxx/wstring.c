/* libc++ ABI v1 (Darwin x86-64): std::__1::basic_string<wchar_t>. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "dx.h"

/* Like the char specialization, the short size shares the low
 * byte with the long flag. wchar_t storage starts at offset 4, so 5 units
 * fit inline, including the terminator. Long capacity counts units, not bytes. */
union wstring {
    struct { uint64_t capacity, size; wchar_t *data; } l;
    struct { uint8_t size_tag; wchar_t data[5]; } s;
};
_Static_assert(sizeof(wchar_t) == 4 && sizeof(union wstring) == 24 &&
               offsetof(union wstring, s.data) == 4, "Darwin libc++ wide string ABI");

static bool is_long(const union wstring *s) { return s->s.size_tag & 1; }
static size_t size(const union wstring *s) { return is_long(s) ? s->l.size : s->s.size_tag >> 1; }
static size_t capacity(const union wstring *s) { return is_long(s) ? (s->l.capacity & ~1ULL) - 1 : 4; }
static const wchar_t *cdata(const union wstring *s) { return is_long(s) ? s->l.data : s->s.data; }
static wchar_t *data(union wstring *s) { return is_long(s) ? s->l.data : s->s.data; }

static void set_size(union wstring *s, size_t n) {
    data(s)[n] = 0;
    if (is_long(s)) s->l.size = n;
    else s->s.size_tag = (uint8_t)(n << 1);
}

static wchar_t *allocate(size_t requested, size_t *allocation) {
    if (requested > SIZE_MAX / sizeof(wchar_t) - 2) dx_fatal("libc++ wide string is too large");
    *allocation = (requested + 2) & ~(size_t)1; /* even; leave room for the NUL */
    wchar_t *buf = malloc(*allocation * sizeof *buf);
    if (!buf) dx_fatal("libc++ wide string allocation failed");
    return buf;
}

static union wstring *assign_n(union wstring *s, const wchar_t *p, size_t n) {
    if (n > capacity(s)) {
        size_t allocation;
        wchar_t *buf = allocate(n, &allocation);
        /* Copy before releasing old storage: p can point into s. */
        if (n) memcpy(buf, p, n * sizeof *buf);
        buf[n] = 0;
        if (is_long(s)) free(s->l.data);
        s->l.capacity = allocation | 1;
        s->l.size = n;
        s->l.data = buf;
        return s;
    }
    if (n) memmove(data(s), p, n * sizeof *p);
    set_size(s, n);
    return s;
}

static union wstring *assign_cstr(union wstring *s, const wchar_t *p) {
    return assign_n(s, p, wcslen(p));
}
static union wstring *assign_string(union wstring *s, const union wstring *other) {
    return assign_n(s, cdata(other), size(other));
}
static void copy_ctor(union wstring *s, const union wstring *other) {
    memset(s, 0, sizeof *s);
    assign_string(s, other);
}
static void destroy(union wstring *s) {
    if (is_long(s)) free(s->l.data);
}

static void reserve(union wstring *s, size_t n) {
    if (n <= capacity(s)) return;
    size_t used = size(s), allocation;
    wchar_t *buf = allocate(n, &allocation);
    memcpy(buf, cdata(s), (used + 1) * sizeof *buf);
    if (is_long(s)) free(s->l.data);
    s->l.capacity = allocation | 1;
    s->l.size = used;
    s->l.data = buf;
}

static size_t ensure_append(union wstring *s, size_t used, size_t n) {
    if (n > SIZE_MAX - used) dx_fatal("libc++ wide string is too large");
    size_t total = used + n;
    if (total > capacity(s)) {
        size_t doubled = capacity(s) * 2;
        reserve(s, total < doubled ? doubled : total);
    }
    return total;
}

static union wstring *append_n(union wstring *s, const wchar_t *p, size_t n) {
    if (!n) return s;
    size_t used = size(s);
    uintptr_t p_addr = (uintptr_t)p, base = (uintptr_t)cdata(s);
    bool aliases = p_addr >= base && p_addr - base <= used * sizeof *p;
    size_t offset = aliases ? (p_addr - base) / sizeof *p : 0;
    size_t total = ensure_append(s, used, n);
    memmove(data(s) + used, aliases ? cdata(s) + offset : p, n * sizeof *p);
    set_size(s, total);
    return s;
}

static union wstring *append_cstr(union wstring *s, const wchar_t *p) {
    return append_n(s, p, wcslen(p));
}

static union wstring *append_fill(union wstring *s, size_t n, wchar_t ch) {
    size_t used = size(s), total = ensure_append(s, used, n);
    wchar_t *buf = data(s);
    for (size_t i = used; i < total; i++) buf[i] = ch;
    set_size(s, total);
    return s;
}

static void push_back(union wstring *s, wchar_t ch) { append_fill(s, 1, ch); }

#define WSTRING "__ZNSt3__112basic_stringIwNS_11char_traitsIwEENS_9allocatorIwEEE"
DX_EXPORT(WSTRING "6assignEPKw", assign_cstr);
DX_EXPORT(WSTRING "6assignEPKwm", assign_n);
DX_EXPORT(WSTRING "aSERKS5_", assign_string);
DX_EXPORT(WSTRING "C1ERKS5_", copy_ctor);
DX_EXPORT(WSTRING "C2ERKS5_", copy_ctor);
DX_EXPORT(WSTRING "D1Ev", destroy);
DX_EXPORT(WSTRING "D2Ev", destroy);
DX_EXPORT(WSTRING "6appendEPKw", append_cstr);
DX_EXPORT(WSTRING "6appendEPKwm", append_n);
DX_EXPORT(WSTRING "6appendEmw", append_fill);
DX_EXPORT(WSTRING "7reserveEm", reserve);
DX_EXPORT(WSTRING "9push_backEw", push_back);
