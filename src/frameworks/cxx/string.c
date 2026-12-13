/* libc++ ABI v1 (Darwin x86-64): std::__1::basic_string<char>,
 * numeric string conversions (stoi..stold, to_string), __sort specializations,
 * __next_prime, and random_device. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>

#include "cxx_internal.h"

/* ---- std::__1::basic_string<char> (libc++ ABI v1, normal layout) ---- */

void dx_cxx_str_grow(struct cxx_string *s, size_t need_cap) {
    if (need_cap > SIZE_MAX - 16)
        dx_fatal("libc++: basic_string length overflow");
    size_t cur_cap = cxx_str_cap(s);
    if (need_cap <= cur_cap) return;
    size_t alloc = (need_cap + 1 + 15) & ~(size_t)15;
    if (alloc < 32) alloc = 32;
    if (cur_cap < (SIZE_MAX - 16) / 2) {
        size_t dbl = ((cur_cap + 1) * 2 + 15) & ~(size_t)15;
        if (dbl > alloc) alloc = dbl;
    }
    char *buf = malloc(alloc);
    if (!buf) {
        fprintf(stderr, "bitten: libc++ basic_string out of memory (%zu bytes)\n", alloc);
        abort();
    }
    size_t len = cxx_str_size(s);
    if (len) memcpy(buf, cxx_str_cdata(s), len);
    buf[len] = '\0';
    if (cxx_str_is_long(s)) free(s->u.l.data);
    s->u.l.cap = (uint64_t)(alloc | 1u);
    s->u.l.size = (uint64_t)len;
    s->u.l.data = buf;
}

void dx_cxx_str_init_ptr_len(struct cxx_string *s, const char *p, size_t n) {
    cxx_str_init_empty(s);
    if (n > 22) dx_cxx_str_grow(s, n);
    if (n && p) memcpy(cxx_str_data(s), p, n);
    cxx_str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm", dx_cxx_str_init_ptr_len);

static void d_str_init_fill(struct cxx_string *s, size_t n, char c) {
    cxx_str_init_empty(s);
    if (n > 22) dx_cxx_str_grow(s, n);
    if (n) memset(cxx_str_data(s), (unsigned char)c, n);
    cxx_str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEmc", d_str_init_fill);

void dx_cxx_str_dtor(struct cxx_string *s) {
    if (cxx_str_is_long(s)) {
        free(s->u.l.data);
        cxx_str_init_empty(s);
    }
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev", dx_cxx_str_dtor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED2Ev", dx_cxx_str_dtor);

/* libc++ returns a reference for at(), which crosses the ABI as a pointer. */
static const char *d_cxx_str_at_const(const struct cxx_string *s, size_t index) {
    if (index >= cxx_str_size(s))
        dx_fatal("libc++ basic_string::at: index %zu out of range", index);
    return cxx_str_cdata(s) + index;
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE2atEm", d_cxx_str_at_const);

static char *d_cxx_str_at(struct cxx_string *s, size_t index) {
    return (char *)d_cxx_str_at_const(s, index);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE2atEm", d_cxx_str_at);

static size_t d_cxx_str_find_char(const struct cxx_string *s, char needle, size_t pos) {
    size_t size = cxx_str_size(s);
    if (pos >= size) return SIZE_MAX;
    const char *start = cxx_str_cdata(s);
    const char *hit = memchr(start + pos, (unsigned char)needle, size - pos);
    return hit ? (size_t)(hit - start) : SIZE_MAX;
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE4findEcm", d_cxx_str_find_char);

static size_t d_cxx_str_find_n(const struct cxx_string *s, const char *needle, size_t pos, size_t n) {
    size_t size = cxx_str_size(s);
    if (n == 0) return pos <= size ? pos : SIZE_MAX;
    if (!needle || pos >= size || n > size - pos) return SIZE_MAX;
    const char *start = cxx_str_cdata(s);
    const char *hit = memmem(start + pos, size - pos, needle, n);
    return hit ? (size_t)(hit - start) : SIZE_MAX;
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE4findEPKcmm", d_cxx_str_find_n);

static size_t d_cxx_str_find_cstr(const struct cxx_string *s, const char *needle, size_t pos) {
    return d_cxx_str_find_n(s, needle, pos, needle ? strlen(needle) : 0);
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE4findEPKcm", d_cxx_str_find_cstr);

static size_t d_cxx_str_rfind_char(const struct cxx_string *s, char ch, size_t pos) {
    const char *data = cxx_str_cdata(s);
    size_t length = cxx_str_size(s);
    size_t i = pos < length ? pos + 1 : length;
    while (i) {
        if (data[--i] == ch) return i;
    }
    return SIZE_MAX;
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5rfindEcm", d_cxx_str_rfind_char);

static size_t d_cxx_str_rfind_n(const struct cxx_string *s, const char *needle, size_t pos, size_t n) {
    const char *data = cxx_str_cdata(s);
    size_t length = cxx_str_size(s);
    if (n == 0) return pos < length ? pos : length;
    if (!needle || n > length) return SIZE_MAX;
    size_t max_start = length - n;
    size_t i = pos < max_start ? pos : max_start;
    for (;;) {
        if (memcmp(data + i, needle, n) == 0) return i;
        if (i == 0) return SIZE_MAX;
        --i;
    }
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5rfindEPKcmm", d_cxx_str_rfind_n);

static size_t d_cxx_str_rfind_cstr(const struct cxx_string *s, const char *needle, size_t pos) {
    return d_cxx_str_rfind_n(s, needle, pos, needle ? strlen(needle) : 0);
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5rfindEPKcm", d_cxx_str_rfind_cstr);

static int d_string_compare_substr_n(const struct cxx_string *self, size_t pos,
                                     size_t count, const char *other, size_t other_len) {
    size_t length = cxx_str_size(self);
    if (pos > length) dx_fatal("libc++: basic_string::compare position out of range");
    if (count > length - pos) count = length - pos;
    size_t prefix = count < other_len ? count : other_len;
    int cmp = prefix ? memcmp(cxx_str_cdata(self) + pos, other, prefix) : 0;
    return cmp ? cmp : (count > other_len) - (count < other_len);
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEmmPKcm", d_string_compare_substr_n);

static int d_string_compare_substr(const struct cxx_string *self, size_t pos,
                                   size_t count, const char *other) {
    return d_string_compare_substr_n(self, pos, count, other, strlen(other));
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEmmPKc", d_string_compare_substr);

static int d_string_compare_cstr(const struct cxx_string *self, const char *other) {
    return d_string_compare_substr(self, 0, cxx_str_size(self), other);
}
DX_EXPORT("__ZNKSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEPKc", d_string_compare_cstr);

static bool ptr_overlaps_string(const struct cxx_string *s, const char *p, size_t n) {
    if (!p || !n) return false;
    uintptr_t p_lo = (uintptr_t)p;
    uintptr_t s_lo = (uintptr_t)cxx_str_cdata(s);
    uintptr_t s_hi = s_lo + cxx_str_size(s) + 1;
    if (p_lo >= s_hi) return false;
    if (n > UINTPTR_MAX - p_lo) return true;
    return p_lo + n > s_lo;
}

static struct cxx_string *str_assign_n(struct cxx_string *s, const char *p, size_t n) {
    if (n > cxx_str_cap(s)) {
        if (n > SIZE_MAX - 16) dx_fatal("libc++: basic_string length overflow");
        /* Copy safely before freeing even if p aliases s's buffer. */
        size_t alloc = (n + 1 + 15) & ~(size_t)15;
        if (alloc < 32) alloc = 32;
        char *buf = malloc(alloc);
        if (!buf) dx_fatal("libc++: basic_string out of memory (%zu bytes)", alloc);
        if (n && p) memcpy(buf, p, n);
        buf[n] = '\0';
        if (cxx_str_is_long(s)) free(s->u.l.data);
        s->u.l.cap = (uint64_t)(alloc | 1u);
        s->u.l.size = (uint64_t)n;
        s->u.l.data = buf;
        return s;
    }
    char *dst = cxx_str_data(s);
    if (n && p) memmove(dst, p, n);
    cxx_str_set_size(s, n);
    return s;
}

static struct cxx_string *str_append_n(struct cxx_string *s, const char *p, size_t n) {
    if (!n) return s;
    size_t cur = cxx_str_size(s);
    if (n > SIZE_MAX - 16 - cur)
        dx_fatal("libc++ basic_string::append: result too large");
    size_t total = cur + n;
    char *tmp = NULL;
    if (ptr_overlaps_string(s, p, n)) {
        tmp = malloc(n);
        if (!tmp) dx_fatal("libc++ basic_string::append: out of memory");
        memcpy(tmp, p, n);
        p = tmp;
    }
    if (total > cxx_str_cap(s)) dx_cxx_str_grow(s, total);
    if (p) memcpy(cxx_str_data(s) + cur, p, n);
    cxx_str_set_size(s, total);
    free(tmp);
    return s;
}

static struct cxx_string *d_cxx_str_append_n(struct cxx_string *s, const char *p, size_t n) {
    return str_append_n(s, p, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKcm", d_cxx_str_append_n);

static struct cxx_string *d_cxx_str_append_fill(struct cxx_string *s, size_t n, char c) {
    if (!n) return s;
    size_t old = cxx_str_size(s);
    if (n > SIZE_MAX - 16 - old)
        dx_fatal("libc++ basic_string::append: result too large");
    size_t total = old + n;
    if (total > cxx_str_cap(s)) dx_cxx_str_grow(s, total);
    memset(cxx_str_data(s) + old, (unsigned char)c, n);
    cxx_str_set_size(s, total);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEmc", d_cxx_str_append_fill);

static struct cxx_string *d_cxx_str_append_cstr(struct cxx_string *s, const char *p) {
    return str_append_n(s, p, p ? strlen(p) : 0);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKc", d_cxx_str_append_cstr);

static struct cxx_string *d_cxx_str_append_str(struct cxx_string *s, const struct cxx_string *other) {
    return str_append_n(s, cxx_str_cdata(other), cxx_str_size(other));
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendERKS5_", d_cxx_str_append_str);

static struct cxx_string *d_cxx_str_assign_n(struct cxx_string *s, const char *p, size_t n) {
    return str_assign_n(s, p, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEPKcm", d_cxx_str_assign_n);

static struct cxx_string *d_cxx_str_assign_cstr(struct cxx_string *s, const char *p) {
    return str_assign_n(s, p, p ? strlen(p) : 0);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEPKc", d_cxx_str_assign_cstr);

static struct cxx_string *d_cxx_str_assign_op(struct cxx_string *s, const struct cxx_string *other) {
    if (s == other) return s;
    return str_assign_n(s, cxx_str_cdata(other), cxx_str_size(other));
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEaSERKS5_", d_cxx_str_assign_op);

static void d_cxx_str_resize(struct cxx_string *s, size_t n, char ch) {
    size_t cur = cxx_str_size(s);
    if (n > cur) {
        if (n > cxx_str_cap(s)) dx_cxx_str_grow(s, n);
        memset(cxx_str_data(s) + cur, (unsigned char)ch, n - cur);
    }
    cxx_str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6resizeEmc", d_cxx_str_resize);

static void d_cxx_str_reserve(struct cxx_string *s, size_t n) {
    if (n > cxx_str_cap(s)) dx_cxx_str_grow(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7reserveEm", d_cxx_str_reserve);

static void d_cxx_str_push_back(struct cxx_string *s, char ch) {
    d_cxx_str_append_fill(s, 1, ch);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE9push_backEc", d_cxx_str_push_back);

static struct cxx_string *d_cxx_str_erase(struct cxx_string *s, size_t pos, size_t count) {
    size_t cur = cxx_str_size(s);
    if (pos > cur) dx_fatal("libc++: basic_string::erase position out of range");
    size_t avail = cur - pos;
    if (count > avail) count = avail;
    char *dst = cxx_str_data(s);
    size_t tail = cur - (pos + count);
    if (tail) memmove(dst + pos, dst + pos + count, tail);
    cxx_str_set_size(s, cur - count);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5eraseEmm", d_cxx_str_erase);

static struct cxx_string *d_cxx_str_assign_ch(struct cxx_string *s, size_t n, char ch) {
    if (n > cxx_str_cap(s)) dx_cxx_str_grow(s, n);
    if (n) memset(cxx_str_data(s), (unsigned char)ch, n);
    cxx_str_set_size(s, n);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEmc", d_cxx_str_assign_ch);

static struct cxx_string *d_cxx_str_replace_n(struct cxx_string *s, size_t pos, size_t n1,
                                              const char *p, size_t n2) {
    size_t cur = cxx_str_size(s);
    if (pos > cur) dx_fatal("libc++: basic_string::replace position out of range");
    size_t avail = cur - pos;
    if (n1 > avail) n1 = avail;
    size_t base_sz = cur - n1;
    if (n2 > SIZE_MAX - 16 - base_sz)
        dx_fatal("libc++: basic_string::replace length overflow");
    size_t new_sz = base_sz + n2;
    char *tmp = NULL;
    if (ptr_overlaps_string(s, p, n2)) {
        tmp = malloc(n2);
        if (!tmp) dx_fatal("libc++: basic_string::replace out of memory");
        memcpy(tmp, p, n2);
        p = tmp;
    }
    if (new_sz > cxx_str_cap(s)) dx_cxx_str_grow(s, new_sz);
    char *dst = cxx_str_data(s);
    size_t tail = cur - (pos + n1);
    if (tail && n1 != n2) memmove(dst + pos + n2, dst + pos + n1, tail);
    if (n2 && p) memcpy(dst + pos, p, n2);
    cxx_str_set_size(s, new_sz);
    free(tmp);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7replaceEmmPKcm", d_cxx_str_replace_n);

static struct cxx_string *d_cxx_str_insert_n(struct cxx_string *s, size_t pos, const char *p, size_t n) {
    if (pos > cxx_str_size(s)) dx_fatal("libc++: basic_string::insert position out of range");
    return d_cxx_str_replace_n(s, pos, 0, p, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKcm", d_cxx_str_insert_n);

static struct cxx_string *d_cxx_str_insert_cstr(struct cxx_string *s, size_t pos, const char *p) {
    if (pos > cxx_str_size(s)) dx_fatal("libc++: basic_string::insert position out of range");
    return d_cxx_str_insert_n(s, pos, p, p ? strlen(p) : 0);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKc", d_cxx_str_insert_cstr);

static void d_cxx_str_grow_by(struct cxx_string *s, size_t old_cap, size_t delta_cap, size_t old_sz,
                              size_t n_copy, size_t n_del, size_t n_add) {
    if (delta_cap > SIZE_MAX - 16 - old_cap)
        dx_fatal("libc++: basic_string::__grow_by length overflow");
    size_t need = old_cap + delta_cap;
    size_t new_alloc = need + 1;
    if (new_alloc < 32) new_alloc = 32;
    if (old_cap < (SIZE_MAX - 16) / 2) {
        size_t grow = old_cap * 2 + 1;
        if (new_alloc < grow) new_alloc = grow;
    }
    new_alloc = (new_alloc + 15u) & ~(size_t)15u;
    char *buf = malloc(new_alloc);
    if (!buf) dx_fatal("libc++: basic_string::__grow_by out of memory");
    const char *old_ptr = cxx_str_cdata(s);
    if (n_copy) memcpy(buf, old_ptr, n_copy);
    size_t sec_cp = old_sz > n_copy + n_del ? old_sz - n_copy - n_del : 0;
    if (sec_cp) memcpy(buf + n_copy + n_add, old_ptr + n_copy + n_del, sec_cp);
    buf[old_sz - n_del + n_add] = '\0';
    if (cxx_str_is_long(s)) free(s->u.l.data);
    s->u.l.cap = new_alloc | 1ull;
    s->u.l.size = old_sz - n_del + n_add;
    s->u.l.data = buf;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE9__grow_byEmmmmmm", d_cxx_str_grow_by);

static void d_cxx_str_copy_ctor(struct cxx_string *s, const struct cxx_string *other) {
    cxx_str_init_empty(s);
    str_assign_n(s, cxx_str_cdata(other), cxx_str_size(other));
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_", d_cxx_str_copy_ctor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC2ERKS5_", d_cxx_str_copy_ctor);

static void d_cxx_str_substr_ctor(struct cxx_string *s, const struct cxx_string *other,
                                  size_t pos, size_t n, const void *alloc) {
    (void)alloc;
    cxx_str_init_empty(s);
    size_t cur = cxx_str_size(other);
    if (pos > cur) dx_fatal("libc++: basic_string substring position out of range");
    size_t avail = cur - pos;
    if (n > avail) n = avail;
    str_assign_n(s, cxx_str_cdata(other) + pos, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_mmRKS4_", d_cxx_str_substr_ctor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC2ERKS5_mmRKS4_", d_cxx_str_substr_ctor);

/* operator+(const char *lhs, const basic_string<char> &rhs) -> returns 24-byte struct via sret (%rdi) */
static struct cxx_string d_cxx_str_plus_cstr(const char *lhs, const struct cxx_string *rhs) {
    struct cxx_string out;
    cxx_str_init_empty(&out);
    if (lhs) str_append_n(&out, lhs, strlen(lhs));
    if (rhs) str_append_n(&out, cxx_str_cdata(rhs), cxx_str_size(rhs));
    return out;
}
DX_EXPORT("__ZNSt3__1plIcNS_11char_traitsIcEENS_9allocatorIcEEEENS_12basic_stringIT_T0_T1_EEPKS6_RKS9_", d_cxx_str_plus_cstr);

/* ---- std::__1::to_string ----
 * On x86-64 SysV ABI, 24-byte struct cxx_string is returned via hidden sret (%rdi),
 * matching Darwin libc++'s non-trivial std::__1::string return ABI. */

#define DX_INTEGER_TO_STRING(code, type, decimal_fmt)                   \
    static struct cxx_string d_to_string_##code(type value) {           \
        struct cxx_string out;                                          \
        char decimal[32];                                               \
        int n = snprintf(decimal, sizeof decimal, decimal_fmt, value);  \
        dx_cxx_str_init_ptr_len(&out, decimal, n > 0 ? (size_t)n : 0);  \
        return out;                                                     \
    }                                                                   \
    DX_EXPORT("__ZNSt3__19to_stringE" #code, d_to_string_##code)

DX_INTEGER_TO_STRING(i, int, "%d");
DX_INTEGER_TO_STRING(j, unsigned int, "%u");
DX_INTEGER_TO_STRING(l, long, "%ld");
DX_INTEGER_TO_STRING(m, unsigned long, "%lu");
DX_INTEGER_TO_STRING(x, long long, "%lld");
DX_INTEGER_TO_STRING(y, unsigned long long, "%llu");
#undef DX_INTEGER_TO_STRING

#define DX_FLOAT_TO_STRING(code, type, fmt)                              \
    static struct cxx_string d_to_string_##code(type value) {            \
        struct cxx_string out;                                           \
        char *buf = NULL;                                                \
        int n = asprintf(&buf, fmt, value);                              \
        if (n < 0 || !buf) dx_fatal("libc++ to_string: out of memory");  \
        dx_cxx_str_init_ptr_len(&out, buf, (size_t)n);                   \
        free(buf);                                                       \
        return out;                                                      \
    }                                                                    \
    DX_EXPORT("__ZNSt3__19to_stringE" #code, d_to_string_##code)

DX_FLOAT_TO_STRING(f, float, "%f");
DX_FLOAT_TO_STRING(d, double, "%f");
DX_FLOAT_TO_STRING(e, long double, "%Lf");
#undef DX_FLOAT_TO_STRING

/* ---- Numeric string conversions (stoi..stold) ----
 * Terminate cleanly via dx_fatal on invalid/out-of-range inputs where libc++
 * would throw std::invalid_argument or std::out_of_range. */

static void conversion_position(const char *name, const char *start, char *end,
                                int status, size_t *pos) {
    if (start == end || status == EINVAL)
        dx_fatal("libc++ %s: invalid numeric string", name);
    if (status == ERANGE)
        dx_fatal("libc++ %s: result out of range", name);
    if (pos) *pos = (size_t)(end - start);
}

#define FROM_INTEGER(name, type, func, tail)                                                  \
    static type d_cxx_##name(const struct cxx_string *s, size_t *pos, int base) {              \
        if (!s) dx_fatal("libc++ " #name ": null string");                                     \
        if (base != 0 && (base < 2 || base > 36)) dx_fatal("libc++ " #name ": invalid base");  \
        const char *start = cxx_str_cdata(s);                                                  \
        char *end = NULL;                                                                      \
        int old_errno = errno;                                                                 \
        errno = 0;                                                                             \
        type result = func(start, &end, base);                                                 \
        int status = errno;                                                                    \
        errno = old_errno;                                                                     \
        conversion_position(#name, start, end, status, pos);                                   \
        return result;                                                                         \
    }                                                                                          \
    DX_EXPORT("__ZNSt3__1" tail "ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPmi", d_cxx_##name)

FROM_INTEGER(stol, long, strtol, "4stol");
FROM_INTEGER(stoll, long long, strtoll, "5stoll");
FROM_INTEGER(stoul, unsigned long, strtoul, "5stoul");
FROM_INTEGER(stoull, unsigned long long, strtoull, "6stoull");
#undef FROM_INTEGER

static int d_cxx_stoi(const struct cxx_string *s, size_t *pos, int base) {
    size_t used = 0;
    long v = d_cxx_stol(s, &used, base);
    if (v < INT_MIN || v > INT_MAX)
        dx_fatal("libc++ stoi: result out of range");
    if (pos) *pos = used;
    return (int)v;
}
DX_EXPORT("__ZNSt3__14stoiERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPmi", d_cxx_stoi);

#define FROM_FLOAT(name, type, func, tail)                                                     \
    static type d_cxx_##name(const struct cxx_string *s, size_t *pos) {                        \
        if (!s) dx_fatal("libc++ " #name ": null string");                                     \
        const char *start = cxx_str_cdata(s);                                                  \
        char *end = NULL;                                                                      \
        int old_errno = errno;                                                                 \
        errno = 0;                                                                             \
        type result = func(start, &end);                                                       \
        int status = errno;                                                                    \
        errno = old_errno;                                                                     \
        conversion_position(#name, start, end, status, pos);                                   \
        return result;                                                                         \
    }                                                                                          \
    DX_EXPORT("__ZNSt3__1" tail "ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPm", d_cxx_##name)

FROM_FLOAT(stof, float, strtof, "4stof");
FROM_FLOAT(stod, double, strtod, "4stod");
FROM_FLOAT(stold, long double, strtold, "5stold");
#undef FROM_FLOAT

/* ---- std::__1::__sort<__less<T, T>&, T*> specializations ---- */

#define DEFINE_CXX_SORT(code, type)                                                      \
    static int cmp_cxx_##code(const void *a, const void *b) {                            \
        type x = *(const type *)a;                                                       \
        type y = *(const type *)b;                                                       \
        return (x > y) - (x < y);                                                        \
    }                                                                                    \
    static void d_cxx_sort_##code(type *first, type *last, void *comp) {                 \
        (void)comp;                                                                      \
        if (first && last && last > first)                                               \
            qsort(first, (size_t)(last - first), sizeof(type), cmp_cxx_##code);          \
    }                                                                                    \
    DX_EXPORT("__ZNSt3__16__sortIRNS_6__lessI" #code #code "EEP" #code "EEvT0_S5_T_",   \
              d_cxx_sort_##code)

DEFINE_CXX_SORT(c, char);
DEFINE_CXX_SORT(a, signed char);
DEFINE_CXX_SORT(h, unsigned char);
DEFINE_CXX_SORT(s, short);
DEFINE_CXX_SORT(t, unsigned short);
DEFINE_CXX_SORT(i, int);
DEFINE_CXX_SORT(j, unsigned int);
DEFINE_CXX_SORT(l, long);
DEFINE_CXX_SORT(m, unsigned long);
DEFINE_CXX_SORT(x, long long);
DEFINE_CXX_SORT(y, unsigned long long);
DEFINE_CXX_SORT(f, float);
DEFINE_CXX_SORT(d, double);
DEFINE_CXX_SORT(e, long double);
#undef DEFINE_CXX_SORT

/* ---- std::__1::__next_prime & random_device ---- */

static bool is_prime_u64(size_t n) {
    if (n < 2) return false;
    if (n == 2 || n == 3) return true;
    if ((n & 1u) == 0 || n % 3 == 0) return false;
    for (size_t i = 5; i <= n / i; i += 6)
        if (n % i == 0 || n % (i + 2) == 0) return false;
    return true;
}
static size_t d_cxx_next_prime(size_t n) {
    if (n <= 2) return 2;
    if ((n & 1u) == 0) n++;
    while (!is_prime_u64(n)) n += 2;
    return n;
}
DX_EXPORT("__ZNSt3__112__next_primeEm", d_cxx_next_prime);

static void d_random_device_ctor(void *self, const struct cxx_string *token) {
    (void)self;
    (void)token;
}
static void d_random_device_dtor(void *self) { (void)self; }
static unsigned int d_random_device_call(void *self) {
    (void)self;
    unsigned int v = 0;
    if (getrandom(&v, sizeof v, 0) != (ssize_t)sizeof v) v = (unsigned int)rand();
    return v;
}
DX_EXPORT("__ZNSt3__113random_deviceC1ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEE", d_random_device_ctor);
DX_EXPORT("__ZNSt3__113random_deviceC2ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEE", d_random_device_ctor);
DX_EXPORT("__ZNSt3__113random_deviceD1Ev", d_random_device_dtor);
DX_EXPORT("__ZNSt3__113random_deviceD2Ev", d_random_device_dtor);
DX_EXPORT("__ZNSt3__113random_deviceclEv", d_random_device_call);
