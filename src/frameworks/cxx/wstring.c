/* libc++ ABI v1 (Darwin x86-64): std::__1::basic_string<wchar_t>. */
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "dx.h"

/* Darwin libc++ ABI v1 little-endian layout for basic_string<wchar_t> (24 bytes):
 *   short (byte[0] & 1 == 0): size = byte[0] >> 1 (<= 4), data at offset 4 (5 units incl. NUL)
 *   long  (byte[0] & 1 == 1): cap_field = alloc_units | 1 (multiple of 4, >= 8),
 *                             size = words[1], data = (wchar_t *)words[2] */
union cxx_wstring {
    struct {
        uint64_t capacity;
        uint64_t size;
        wchar_t *data;
    } l;
    struct {
        uint8_t size_tag;
        wchar_t data[5];
    } s;
};
_Static_assert(sizeof(wchar_t) == 4 && sizeof(union cxx_wstring) == 24 &&
               offsetof(union cxx_wstring, s.data) == 4,
               "Darwin libc++ basic_string<wchar_t> ABI v1 layout");

static inline bool wstr_is_long(const union cxx_wstring *s) { return (s->s.size_tag & 1u) != 0; }
static inline size_t wstr_size(const union cxx_wstring *s) { return wstr_is_long(s) ? (size_t)s->l.size : (size_t)(s->s.size_tag >> 1); }
static inline size_t wstr_cap(const union cxx_wstring *s) { return wstr_is_long(s) ? (size_t)((s->l.capacity & ~1ULL) - 1) : 4u; }
static inline const wchar_t *wstr_cdata(const union cxx_wstring *s) { return wstr_is_long(s) ? s->l.data : s->s.data; }
static inline wchar_t *wstr_data(union cxx_wstring *s) { return wstr_is_long(s) ? s->l.data : s->s.data; }

static inline void wstr_set_size(union cxx_wstring *s, size_t n) {
    wstr_data(s)[n] = 0;
    if (wstr_is_long(s)) s->l.size = n;
    else s->s.size_tag = (uint8_t)(n << 1);
}

static wchar_t *wstr_alloc(size_t requested, size_t *allocation) {
    if (requested > SIZE_MAX / sizeof(wchar_t) - 4)
        dx_fatal("libc++ basic_string<wchar_t>: length overflow");
    /* Match libc++ __recommend: round (requested + 1) up to 4-unit (16-byte) boundary, >= 8. */
    size_t alloc = (requested + 1 + 3) & ~(size_t)3;
    if (alloc < 8) alloc = 8;
    wchar_t *buf = malloc(alloc * sizeof *buf);
    if (!buf) dx_fatal("libc++ basic_string<wchar_t>: allocation failed");
    *allocation = alloc;
    return buf;
}

static void d_wstr_reserve(union cxx_wstring *s, size_t n) {
    if (n <= wstr_cap(s)) return;
    size_t used = wstr_size(s);
    size_t allocation = 0;
    wchar_t *buf = wstr_alloc(n, &allocation);
    memcpy(buf, wstr_cdata(s), (used + 1) * sizeof *buf);
    if (wstr_is_long(s)) free(s->l.data);
    s->l.capacity = (uint64_t)(allocation | 1u);
    s->l.size = used;
    s->l.data = buf;
}

static union cxx_wstring *d_wstr_assign_n(union cxx_wstring *s, const wchar_t *p, size_t n) {
    if (n > wstr_cap(s)) {
        size_t allocation = 0;
        wchar_t *buf = wstr_alloc(n, &allocation);
        /* Copy before freeing old storage in case p aliases s. */
        if (n && p) memcpy(buf, p, n * sizeof *buf);
        buf[n] = 0;
        if (wstr_is_long(s)) free(s->l.data);
        s->l.capacity = (uint64_t)(allocation | 1u);
        s->l.size = n;
        s->l.data = buf;
        return s;
    }
    if (n && p) memmove(wstr_data(s), p, n * sizeof *p);
    wstr_set_size(s, n);
    return s;
}

static void d_wstr_init_ptr_len(union cxx_wstring *s, const wchar_t *p, size_t n) {
    memset(s, 0, sizeof *s);
    d_wstr_assign_n(s, p, n);
}

static void d_wstr_init_fill(union cxx_wstring *s, size_t n, wchar_t ch) {
    memset(s, 0, sizeof *s);
    if (n > wstr_cap(s)) d_wstr_reserve(s, n);
    wchar_t *buf = wstr_data(s);
    for (size_t i = 0; i < n; i++) buf[i] = ch;
    wstr_set_size(s, n);
}

static union cxx_wstring *d_wstr_assign_cstr(union cxx_wstring *s, const wchar_t *p) {
    return d_wstr_assign_n(s, p, p ? wcslen(p) : 0);
}

static union cxx_wstring *d_wstr_assign_string(union cxx_wstring *s, const union cxx_wstring *other) {
    if (s == other) return s;
    return d_wstr_assign_n(s, wstr_cdata(other), wstr_size(other));
}

static void d_wstr_copy_ctor(union cxx_wstring *s, const union cxx_wstring *other) {
    memset(s, 0, sizeof *s);
    d_wstr_assign_n(s, wstr_cdata(other), wstr_size(other));
}

static void d_wstr_destroy(union cxx_wstring *s) {
    if (wstr_is_long(s)) {
        free(s->l.data);
        memset(s, 0, sizeof *s);
    }
}

static size_t wstr_ensure_append(union cxx_wstring *s, size_t used, size_t n) {
    if (n > SIZE_MAX / sizeof(wchar_t) - 4 - used)
        dx_fatal("libc++ basic_string<wchar_t>: length overflow");
    size_t total = used + n;
    size_t cur_cap = wstr_cap(s);
    if (total > cur_cap) {
        size_t doubled = cur_cap <= SIZE_MAX / 2 ? cur_cap * 2 : total;
        d_wstr_reserve(s, total < doubled ? doubled : total);
    }
    return total;
}

static union cxx_wstring *d_wstr_append_n(union cxx_wstring *s, const wchar_t *p, size_t n) {
    if (!n) return s;
    size_t used = wstr_size(s);
    uintptr_t p_addr = (uintptr_t)p;
    uintptr_t base = (uintptr_t)wstr_cdata(s);
    bool aliases = p && p_addr >= base && (p_addr - base) <= used * sizeof *p;
    size_t offset = aliases ? (p_addr - base) / sizeof *p : 0;
    size_t total = wstr_ensure_append(s, used, n);
    const wchar_t *src = aliases ? wstr_cdata(s) + offset : p;
    if (src) memmove(wstr_data(s) + used, src, n * sizeof *p);
    wstr_set_size(s, total);
    return s;
}

static union cxx_wstring *d_wstr_append_cstr(union cxx_wstring *s, const wchar_t *p) {
    return d_wstr_append_n(s, p, p ? wcslen(p) : 0);
}

static union cxx_wstring *d_wstr_append_str(union cxx_wstring *s, const union cxx_wstring *other) {
    return d_wstr_append_n(s, wstr_cdata(other), wstr_size(other));
}

static union cxx_wstring *d_wstr_append_fill(union cxx_wstring *s, size_t n, wchar_t ch) {
    if (!n) return s;
    size_t used = wstr_size(s);
    size_t total = wstr_ensure_append(s, used, n);
    wchar_t *buf = wstr_data(s);
    for (size_t i = used; i < total; i++) buf[i] = ch;
    wstr_set_size(s, total);
    return s;
}

static void d_wstr_resize(union cxx_wstring *s, size_t n, wchar_t ch) {
    size_t cur = wstr_size(s);
    if (n > cur) {
        if (n > wstr_cap(s)) d_wstr_reserve(s, n);
        wchar_t *buf = wstr_data(s);
        for (size_t i = cur; i < n; i++) buf[i] = ch;
    }
    wstr_set_size(s, n);
}

static union cxx_wstring *d_wstr_erase(union cxx_wstring *s, size_t pos, size_t count) {
    size_t cur = wstr_size(s);
    if (pos > cur) dx_fatal("libc++ basic_string<wchar_t>::erase: position out of range");
    size_t avail = cur - pos;
    if (count > avail) count = avail;
    wchar_t *dst = wstr_data(s);
    size_t tail = cur - (pos + count);
    if (tail) memmove(dst + pos, dst + pos + count, tail * sizeof *dst);
    wstr_set_size(s, cur - count);
    return s;
}

static void d_wstr_push_back(union cxx_wstring *s, wchar_t ch) {
    d_wstr_append_fill(s, 1, ch);
}

#define WSTRING "__ZNSt3__112basic_stringIwNS_11char_traitsIwEENS_9allocatorIwEEE"
DX_EXPORT(WSTRING "6__initEPKwm", d_wstr_init_ptr_len);
DX_EXPORT(WSTRING "6__initEmw", d_wstr_init_fill);
DX_EXPORT(WSTRING "6assignEPKw", d_wstr_assign_cstr);
DX_EXPORT(WSTRING "6assignEPKwm", d_wstr_assign_n);
DX_EXPORT(WSTRING "aSERKS5_", d_wstr_assign_string);
DX_EXPORT(WSTRING "C1ERKS5_", d_wstr_copy_ctor);
DX_EXPORT(WSTRING "C2ERKS5_", d_wstr_copy_ctor);
DX_EXPORT(WSTRING "D1Ev", d_wstr_destroy);
DX_EXPORT(WSTRING "D2Ev", d_wstr_destroy);
DX_EXPORT(WSTRING "6appendEPKw", d_wstr_append_cstr);
DX_EXPORT(WSTRING "6appendEPKwm", d_wstr_append_n);
DX_EXPORT(WSTRING "6appendEmw", d_wstr_append_fill);
DX_EXPORT(WSTRING "6appendERKS5_", d_wstr_append_str);
DX_EXPORT(WSTRING "7reserveEm", d_wstr_reserve);
DX_EXPORT(WSTRING "6resizeEmw", d_wstr_resize);
DX_EXPORT(WSTRING "5eraseEmm", d_wstr_erase);
DX_EXPORT(WSTRING "9push_backEw", d_wstr_push_back);
#undef WSTRING
