/* libc++ ABI v1 (macOS x86-64) runtime support: std::__1::basic_string<char>,
 * basic_ostream/basic_streambuf/ios_base/locale, thread/this_thread helpers,
 * __sort, and basic Itanium C++ ABI exception/RTTI symbols. */
#define _GNU_SOURCE
#include <errno.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <time.h>

#include "dx.h"

/* ---- std::__1::basic_string<char> (libc++ ABI v1, normal layout) ----
 * 24 bytes:
 *   short (byte[0] & 1 == 0): len = byte[0] >> 1 (<= 22), data = &byte[1]
 *   long  (byte[0] & 1 == 1): cap_field = cap_alloc | 1 (even alloc >= 32),
 *                             size = words[1], data = (char *)words[2] */
struct cxx_string {
    union {
        struct {
            uint64_t cap;
            uint64_t size;
            char *data;
        } l;
        struct {
            uint8_t size_tag;
            char data[23];
        } s;
    } u;
};
_Static_assert(sizeof(struct cxx_string) == 24, "libc++ basic_string is 24 bytes");

static inline bool str_is_long(const struct cxx_string *s) {
    return (s->u.s.size_tag & 1u) != 0;
}

static inline char *str_data(struct cxx_string *s) {
    return str_is_long(s) ? s->u.l.data : s->u.s.data;
}

static inline const char *str_cdata(const struct cxx_string *s) {
    return str_is_long(s) ? s->u.l.data : s->u.s.data;
}

static inline size_t str_size(const struct cxx_string *s) {
    return str_is_long(s) ? (size_t)s->u.l.size : (size_t)(s->u.s.size_tag >> 1);
}

static inline size_t str_cap(const struct cxx_string *s) {
    return str_is_long(s) ? (size_t)((s->u.l.cap & ~1ULL) - 1) : 22u;
}

static inline void str_set_size(struct cxx_string *s, size_t n) {
    if (str_is_long(s)) {
        s->u.l.size = n;
        s->u.l.data[n] = '\0';
    } else {
        s->u.s.size_tag = (uint8_t)(n << 1);
        s->u.s.data[n] = '\0';
    }
}

static void str_init_empty(struct cxx_string *s) {
    memset(s, 0, sizeof *s);
}

static void str_grow(struct cxx_string *s, size_t need_cap);

static void d_str_init_ptr_len(struct cxx_string *s, const char *p, size_t n) {
    str_init_empty(s);
    if (n > 22) str_grow(s, n);
    if (n && p) memcpy(str_data(s), p, n);
    str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEPKcm", d_str_init_ptr_len);

static void d_str_init_fill(struct cxx_string *s, size_t n, char c) {
    str_init_empty(s);
    if (n > 22) str_grow(s, n);
    if (n) memset(str_data(s), (unsigned char)c, n);
    str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6__initEmc", d_str_init_fill);

static void str_grow(struct cxx_string *s, size_t need_cap) {
    size_t cur_cap = str_cap(s);
    if (need_cap <= cur_cap) return;
    size_t alloc = (need_cap + 1 + 15) & ~(size_t)15;
    if (alloc < 32) alloc = 32;
    size_t dbl = (cur_cap + 1) * 2;
    if (dbl > alloc) alloc = (dbl + 15) & ~(size_t)15;
    char *buf = malloc(alloc);
    if (!buf) {
        fprintf(stderr, "bitten: libc++ basic_string out of memory (%zu bytes)\n", alloc);
        abort();
    }
    size_t len = str_size(s);
    if (len) memcpy(buf, str_cdata(s), len);
    buf[len] = '\0';
    if (str_is_long(s)) free(s->u.l.data);
    s->u.l.cap = (uint64_t)(alloc | 1u);
    s->u.l.size = (uint64_t)len;
    s->u.l.data = buf;
}

static struct cxx_string *str_assign_n(struct cxx_string *s, const char *p, size_t n) {
    if (n > str_cap(s)) {
        /* Copy safely even if p aliases s's buffer. */
        size_t alloc = (n + 1 + 15) & ~(size_t)15;
        if (alloc < 32) alloc = 32;
        char *buf = malloc(alloc);
        if (!buf) abort();
        if (n && p) memcpy(buf, p, n);
        buf[n] = '\0';
        if (str_is_long(s)) free(s->u.l.data);
        s->u.l.cap = (uint64_t)(alloc | 1u);
        s->u.l.size = (uint64_t)n;
        s->u.l.data = buf;
        return s;
    }
    char *dst = str_data(s);
    if (n && p) memmove(dst, p, n);
    str_set_size(s, n);
    return s;
}

static struct cxx_string *str_append_n(struct cxx_string *s, const char *p, size_t n) {
    if (!n) return s;
    size_t cur = str_size(s);
    size_t total = cur + n;
    const char *old_data = str_cdata(s);
    bool aliases = p >= old_data && p < old_data + cur;
    size_t alias_off = aliases ? (size_t)(p - old_data) : 0;
    if (total > str_cap(s)) str_grow(s, total);
    char *dst = str_data(s);
    const char *src = aliases ? dst + alias_off : p;
    memmove(dst + cur, src, n);
    str_set_size(s, total);
    return s;
}

static struct cxx_string *d_cxx_str_append_n(struct cxx_string *s, const char *p, size_t n) {
    return str_append_n(s, p, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKcm", d_cxx_str_append_n);

static struct cxx_string *d_cxx_str_append_cstr(struct cxx_string *s, const char *p) {
    return str_append_n(s, p, p ? strlen(p) : 0);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKc", d_cxx_str_append_cstr);

static struct cxx_string *d_cxx_str_append_str(struct cxx_string *s, const struct cxx_string *other) {
    return str_append_n(s, str_cdata(other), str_size(other));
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
    return str_assign_n(s, str_cdata(other), str_size(other));
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEaSERKS5_", d_cxx_str_assign_op);

static void d_cxx_str_resize(struct cxx_string *s, size_t n, char ch) {
    size_t cur = str_size(s);
    if (n > cur) {
        if (n > str_cap(s)) str_grow(s, n);
        memset(str_data(s) + cur, (unsigned char)ch, n - cur);
    }
    str_set_size(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6resizeEmc", d_cxx_str_resize);

static void d_cxx_str_reserve(struct cxx_string *s, size_t n) {
    if (n > str_cap(s)) str_grow(s, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7reserveEm", d_cxx_str_reserve);

static void d_cxx_str_push_back(struct cxx_string *s, char ch) {
    str_append_n(s, &ch, 1);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE9push_backEc", d_cxx_str_push_back);

static struct cxx_string *d_cxx_str_erase(struct cxx_string *s, size_t pos, size_t count) {
    size_t cur = str_size(s);
    if (pos >= cur) return s;
    size_t avail = cur - pos;
    if (count > avail) count = avail;
    char *dst = str_data(s);
    size_t tail = cur - (pos + count);
    if (tail) memmove(dst + pos, dst + pos + count, tail);
    str_set_size(s, cur - count);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5eraseEmm", d_cxx_str_erase);

static struct cxx_string *d_cxx_str_assign_ch(struct cxx_string *s, size_t n, char ch) {
    if (n > str_cap(s)) str_grow(s, n);
    if (n) memset(str_data(s), (unsigned char)ch, n);
    str_set_size(s, n);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEmc", d_cxx_str_assign_ch);

static struct cxx_string *d_cxx_str_replace_n(struct cxx_string *s, size_t pos, size_t n1, const char *p, size_t n2) {
    size_t cur = str_size(s);
    if (pos > cur) pos = cur;
    size_t avail = cur - pos;
    if (n1 > avail) n1 = avail;
    size_t new_sz = cur - n1 + n2;
    const char *old_data = str_cdata(s);
    bool aliases = p && n2 > 0 && p >= old_data && p < old_data + cur;
    char *tmp = NULL;
    if (aliases) {
        tmp = malloc(n2);
        if (tmp) memcpy(tmp, p, n2);
        p = tmp;
    }
    if (new_sz > str_cap(s)) str_grow(s, new_sz);
    char *dst = str_data(s);
    size_t tail = cur - (pos + n1);
    if (tail && n1 != n2) memmove(dst + pos + n2, dst + pos + n1, tail);
    if (n2 && p) memcpy(dst + pos, p, n2);
    str_set_size(s, new_sz);
    free(tmp);
    return s;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7replaceEmmPKcm", d_cxx_str_replace_n);

static struct cxx_string *d_cxx_str_insert_n(struct cxx_string *s, size_t pos, const char *p, size_t n) {
    return d_cxx_str_replace_n(s, pos, 0, p, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKcm", d_cxx_str_insert_n);

static void d_cxx_str_grow_by(struct cxx_string *s, size_t old_cap, size_t delta_cap, size_t old_sz,
                              size_t n_copy, size_t n_del, size_t n_add) {
    size_t need = old_cap + delta_cap;
    size_t new_alloc = need + 1;
    if (new_alloc < 32) new_alloc = 32;
    size_t grow = old_cap * 2 + 1;
    if (new_alloc < grow) new_alloc = grow;
    new_alloc = (new_alloc + 15u) & ~(size_t)15u;
    char *buf = malloc(new_alloc);
    if (!buf) dx_fatal("libc++: basic_string::__grow_by out of memory");
    const char *old_ptr = str_cdata(s);
    if (n_copy) memcpy(buf, old_ptr, n_copy);
    size_t sec_cp = old_sz > n_copy + n_del ? old_sz - n_copy - n_del : 0;
    if (sec_cp) memcpy(buf + n_copy + n_add, old_ptr + n_copy + n_del, sec_cp);
    buf[old_sz - n_del + n_add] = '\0';
    if (str_is_long(s)) free(s->u.l.data);
    s->u.l.cap = new_alloc | 1ull;
    s->u.l.size = old_sz - n_del + n_add;
    s->u.l.data = buf;
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE9__grow_byEmmmmmm", d_cxx_str_grow_by);

static void d_cxx_str_copy_ctor(struct cxx_string *s, const struct cxx_string *other) {
    str_init_empty(s);
    str_assign_n(s, str_cdata(other), str_size(other));
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_", d_cxx_str_copy_ctor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC2ERKS5_", d_cxx_str_copy_ctor);

static void d_cxx_str_substr_ctor(struct cxx_string *s, const struct cxx_string *other,
                                  size_t pos, size_t n, const void *alloc) {
    (void)alloc;
    str_init_empty(s);
    size_t cur = str_size(other);
    if (pos >= cur) return;
    size_t avail = cur - pos;
    if (n > avail) n = avail;
    str_assign_n(s, str_cdata(other) + pos, n);
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_mmRKS4_", d_cxx_str_substr_ctor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC2ERKS5_mmRKS4_", d_cxx_str_substr_ctor);

static void d_cxx_str_dtor(struct cxx_string *s) {
    if (str_is_long(s)) {
        free(s->u.l.data);
        str_init_empty(s);
    }
}
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev", d_cxx_str_dtor);
DX_EXPORT("__ZNSt3__112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED2Ev", d_cxx_str_dtor);

/* operator+(const char *lhs, const basic_string<char> &rhs) -> returns 24-byte struct via sret (rdi) */
static struct cxx_string d_cxx_str_plus_cstr(const char *lhs, const struct cxx_string *rhs) {
    struct cxx_string out;
    str_init_empty(&out);
    if (lhs) str_append_n(&out, lhs, strlen(lhs));
    if (rhs) str_append_n(&out, str_cdata(rhs), str_size(rhs));
    return out;
}
DX_EXPORT("__ZNSt3__1plIcNS_11char_traitsIcEENS_9allocatorIcEEEENS_12basic_stringIT_T0_T1_EEPKS6_RKS9_", d_cxx_str_plus_cstr);

/* ---- std::__1::__sort<__less<uint64_t,uint64_t>&, uint64_t*> ---- */

static int cmp_u64(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}
static void d_cxx_sort_u64(uint64_t *first, uint64_t *last, void *comp) {
    (void)comp;
    if (first && last && last > first) qsort(first, (size_t)(last - first), sizeof(uint64_t), cmp_u64);
}
DX_EXPORT("__ZNSt3__16__sortIRNS_6__lessIyyEEPyEEvT0_S5_T_", d_cxx_sort_u64);

/* ---- std::__1::this_thread & thread ---- */

static void d_cxx_sleep_for(const int64_t *ns_ptr) {
    if (!ns_ptr || *ns_ptr <= 0) return;
    struct timespec ts = {*ns_ptr / 1000000000LL, *ns_ptr % 1000000000LL};
    nanosleep(&ts, NULL);
}
DX_EXPORT("__ZNSt3__111this_thread9sleep_forERKNS_6chrono8durationIxNS_5ratioILl1ELl1000000000EEEEE", d_cxx_sleep_for);

static void d_cxx_thread_detach(pthread_t *self) {
    if (self && *self) {
        pthread_detach(*self);
        *self = 0;
    }
}
DX_EXPORT("__ZNSt3__16thread6detachEv", d_cxx_thread_detach);

static void d_cxx_thread_dtor(pthread_t *self) {
    if (self && *self) {
        pthread_detach(*self);
        *self = 0;
    }
}
DX_EXPORT("__ZNSt3__16threadD1Ev", d_cxx_thread_dtor);
DX_EXPORT("__ZNSt3__16threadD2Ev", d_cxx_thread_dtor);

static pthread_key_t cxx_tls_key;
static pthread_once_t cxx_tls_once = PTHREAD_ONCE_INIT;
static void init_cxx_tls(void) { pthread_key_create(&cxx_tls_key, NULL); }

struct cxx_tls_slot {
    void *ptr;
};
static _Thread_local struct cxx_tls_slot cxx_thread_slot;

static void *d_cxx_thread_local_data(void) {
    pthread_once(&cxx_tls_once, init_cxx_tls);
    return &cxx_thread_slot;
}
DX_EXPORT("__ZNSt3__119__thread_local_dataEv", d_cxx_thread_local_data);

static void d_cxx_thread_struct_ctor(void *self) { (void)self; }
static void d_cxx_thread_struct_dtor(void *self) { (void)self; }
DX_EXPORT("__ZNSt3__115__thread_structC1Ev", d_cxx_thread_struct_ctor);
DX_EXPORT("__ZNSt3__115__thread_structC2Ev", d_cxx_thread_struct_ctor);
DX_EXPORT("__ZNSt3__115__thread_structD1Ev", d_cxx_thread_struct_dtor);
DX_EXPORT("__ZNSt3__115__thread_structD2Ev", d_cxx_thread_struct_dtor);

/* ---- std::__1::locale / ctype / ios_base / basic_streambuf / basic_ostream ---- */

static int32_t d_ctype_char_id = 1;
DX_EXPORT("__ZNSt3__15ctypeIcE2idE", &d_ctype_char_id);

struct cxx_locale {
    void *imp;
};
static struct cxx_locale classic_locale = {NULL};

static const struct cxx_locale *d_locale_classic(void) { return &classic_locale; }
DX_EXPORT("__ZNSt3__16locale7classicEv", d_locale_classic);

static void d_locale_ctor(struct cxx_locale *self) { if (self) self->imp = NULL; }
static void d_locale_ctor_name(struct cxx_locale *self, const char *name) {
    (void)name;
    if (self) self->imp = NULL;
}
static void d_locale_copy(struct cxx_locale *self, const struct cxx_locale *other) {
    if (self) self->imp = other ? other->imp : NULL;
}
static struct cxx_locale *d_locale_assign(struct cxx_locale *self, const struct cxx_locale *other) {
    if (self) self->imp = other ? other->imp : NULL;
    return self;
}
/* std::__1::locale has a non-trivial destructor, so Itanium x86-64 ABI returns it via hidden sret (%rdi). */
static struct cxx_locale *d_locale_global(struct cxx_locale *ret, const struct cxx_locale *other) {
    void *prev = classic_locale.imp;
    if (other) classic_locale.imp = other->imp;
    if (ret) ret->imp = prev;
    return ret;
}
static bool d_locale_eq(const struct cxx_locale *self, const struct cxx_locale *other) {
    return (self ? self->imp : NULL) == (other ? other->imp : NULL);
}
static bool d_locale_has_facet(const struct cxx_locale *self, const void *id) {
    (void)self;
    return id == &d_ctype_char_id;
}
static void d_locale_dtor(struct cxx_locale *self) { (void)self; }
static void d_locale_facet_dtor(void *self) { (void)self; }
static void d_locale_facet_zero(void *self) { free(self); }
static void *d_locale_facet_ti[2] = { NULL, (void *)"NSt3__16locale5facetE" };
DX_EXPORT("__ZNSt3__16localeC1Ev", d_locale_ctor);
DX_EXPORT("__ZNSt3__16localeC2Ev", d_locale_ctor);
DX_EXPORT("__ZNSt3__16localeC1EPKc", d_locale_ctor_name);
DX_EXPORT("__ZNSt3__16localeC2EPKc", d_locale_ctor_name);
DX_EXPORT("__ZNSt3__16localeC1ERKS0_", d_locale_copy);
DX_EXPORT("__ZNSt3__16localeC2ERKS0_", d_locale_copy);
DX_EXPORT("__ZNSt3__16localeaSERKS0_", d_locale_assign);
DX_EXPORT("__ZNSt3__16locale6globalERKS0_", d_locale_global);
DX_EXPORT("__ZNKSt3__16localeeqERKS0_", d_locale_eq);
DX_EXPORT("__ZNKSt3__16locale9has_facetERNS0_2idE", d_locale_has_facet);
DX_EXPORT("__ZNSt3__16localeD1Ev", d_locale_dtor);
DX_EXPORT("__ZNSt3__16localeD2Ev", d_locale_dtor);
DX_EXPORT("__ZNSt3__16locale5facetD1Ev", d_locale_facet_dtor);
DX_EXPORT("__ZNSt3__16locale5facetD2Ev", d_locale_facet_dtor);
DX_EXPORT("__ZNSt3__16locale5facet16__on_zero_sharedEv", d_locale_facet_zero);
DX_EXPORT("__ZTINSt3__16locale5facetE", d_locale_facet_ti);

/* Minimal ctype<char> facet object matching libc++'s vtable layout:
 * 0,1: ~facet(), 2: __on_zero_shared(),
 * 3: do_toupper(char), 4: do_toupper(range),
 * 5: do_tolower(char), 6: do_tolower(range),
 * 7: do_widen(char),   8: do_widen(range),
 * 9: do_narrow(char,char), 10: do_narrow(range). */
static char d_ctype_do_widen(const void *self, char c) { (void)self; return c; }
static char d_ctype_do_narrow(const void *self, char c, char dflt) { (void)self; (void)dflt; return c; }
static const char *d_ctype_do_widen_range(const void *self, const char *lo, const char *hi, char *to) {
    (void)self;
    if (lo && hi && to && hi > lo) memcpy(to, lo, (size_t)(hi - lo));
    return hi;
}
static const char *d_ctype_do_narrow_range(const void *self, const char *lo, const char *hi, char dflt, char *to) {
    (void)self; (void)dflt;
    if (lo && hi && to && hi > lo) memcpy(to, lo, (size_t)(hi - lo));
    return hi;
}
static char d_ctype_do_toupper(const void *self, char c) {
    (void)self;
    return (c >= 'a' && c <= 'z') ? (char)(c - 32) : c;
}
static const char *d_ctype_do_toupper_range(const void *self, char *lo, const char *hi) {
    (void)self;
    for (; lo < hi; lo++) if (*lo >= 'a' && *lo <= 'z') *lo = (char)(*lo - 32);
    return hi;
}
static char d_ctype_do_tolower(const void *self, char c) {
    (void)self;
    return (c >= 'A' && c <= 'Z') ? (char)(c + 32) : c;
}
static const char *d_ctype_do_tolower_range(const void *self, char *lo, const char *hi) {
    (void)self;
    for (; lo < hi; lo++) if (*lo >= 'A' && *lo <= 'Z') *lo = (char)(*lo + 32);
    return hi;
}
static void *d_ctype_vtable[16] = {
    NULL, NULL,
    (void *)d_locale_dtor,           /* 0: ~ctype() */
    (void *)d_locale_dtor,           /* 1: ~ctype() deleting */
    (void *)d_locale_dtor,           /* 2: __on_zero_shared() */
    (void *)d_ctype_do_toupper,      /* 3: do_toupper(char) */
    (void *)d_ctype_do_toupper_range,/* 4: do_toupper(range) */
    (void *)d_ctype_do_tolower,      /* 5: do_tolower(char) */
    (void *)d_ctype_do_tolower_range,/* 6: do_tolower(range) */
    (void *)d_ctype_do_widen,        /* 7: do_widen(char) */
    (void *)d_ctype_do_widen_range,  /* 8: do_widen(range) */
    (void *)d_ctype_do_narrow,       /* 9: do_narrow(char, char) */
    (void *)d_ctype_do_narrow_range, /* 10: do_narrow(range) */
    NULL, NULL, NULL,
};
static struct {
    void *vptr;
    uint64_t pad[8];
} classic_ctype = { &d_ctype_vtable[2], {0} };

static const void *d_locale_use_facet(const struct cxx_locale *self, const void *id) {
    (void)self; (void)id;
    return &classic_ctype;
}
DX_EXPORT("__ZNKSt3__16locale9use_facetERNS0_2idE", d_locale_use_facet);

/* libc++ ios_base layout (x86-64):
 * offset 0x00: vptr
 * offset 0x08: __fmtflags_ (uint32)
 * offset 0x10: __precision_ (long)
 * offset 0x18: __width_ (long)
 * offset 0x20: __rdstate_ (uint32)
 * offset 0x24: __exceptions_ (uint32)
 * offset 0x28: __rdbuf_ (void *)
 * offset 0x30: __loc_ (void *)
 * ... total size ~136 bytes */
struct cxx_ios_base {
    void *vptr;
    uint32_t fmtflags;
    uint32_t pad0;
    int64_t precision;
    int64_t width;
    uint32_t rdstate;
    uint32_t exceptions;
    void *rdbuf;
    void *loc;
};

static void d_ios_base_init(struct cxx_ios_base *self, void *sb) {
    if (!self) return;
    self->fmtflags = 0x1002; /* dec | skipws */
    self->precision = 6;
    self->width = 0;
    self->rdstate = sb ? 0 : 4; /* badbit if !sb */
    self->exceptions = 0;
    self->rdbuf = sb;
    self->loc = NULL;
}
DX_EXPORT("__ZNSt3__18ios_base4initEPv", d_ios_base_init);

static void d_ios_base_clear(struct cxx_ios_base *self, uint32_t state) {
    if (self) self->rdstate = self->rdbuf ? state : (state | 4u);
}
DX_EXPORT("__ZNSt3__18ios_base5clearEj", d_ios_base_clear);

static void d_ios_base_set_badbit(struct cxx_ios_base *self) {
    if (self) self->rdstate |= 4u;
}
DX_EXPORT("__ZNSt3__18ios_base33__set_badbit_and_consider_rethrowEv", d_ios_base_set_badbit);

static struct cxx_locale *d_ios_base_getloc(struct cxx_locale *ret, const struct cxx_ios_base *self) {
    if (ret) ret->imp = self ? self->loc : NULL;
    return ret;
}
DX_EXPORT("__ZNKSt3__18ios_base6getlocEv", d_ios_base_getloc);

static struct cxx_locale *d_ios_base_imbue(struct cxx_locale *ret, struct cxx_ios_base *self, const struct cxx_locale *loc) {
    void *prev = self ? self->loc : NULL;
    if (self) self->loc = loc ? loc->imp : NULL;
    if (ret) ret->imp = prev;
    return ret;
}
DX_EXPORT("__ZNSt3__18ios_base5imbueERKNS_6localeE", d_ios_base_imbue);

static void d_basic_ios_dtor(void *self) { (void)self; }
DX_EXPORT("__ZNSt3__19basic_iosIcNS_11char_traitsIcEEED1Ev", d_basic_ios_dtor);
DX_EXPORT("__ZNSt3__19basic_iosIcNS_11char_traitsIcEEED2Ev", d_basic_ios_dtor);

/* basic_streambuf<char> (64 bytes on libc++ x86-64:
 * 0x00 vptr, 0x08 loc, 0x10 binp, 0x18 ninp, 0x20 einp, 0x28 bout, 0x30 nout, 0x38 eout) */
struct cxx_streambuf {
    void **vptr;
    void *loc;
    char *binp, *ninp, *einp;
    char *bout, *nout, *eout;
};

static void d_sb_dtor(void *self) { (void)self; }
static void d_sb_imbue(void *self, const void *loc) { (void)self; (void)loc; }
static void *d_sb_setbuf(void *self, char *s, long n) { (void)s; (void)n; return self; }
static long d_sb_seekoff(void *self, long off, int way, int which) { (void)self; (void)off; (void)way; (void)which; return -1; }
static long d_sb_seekpos(void *self, long pos, int which) { (void)self; (void)pos; (void)which; return -1; }
static int d_sb_sync(void *self) { (void)self; return 0; }
static long d_sb_showmanyc(void *self) { (void)self; return 0; }
static long d_sb_xsgetn(struct cxx_streambuf *self, char *s, long n) {
    if (!self || !s || n <= 0 || !self->ninp || !self->einp) return 0;
    long avail = self->einp - self->ninp;
    if (avail <= 0) return 0;
    long take = n < avail ? n : avail;
    memcpy(s, self->ninp, (size_t)take);
    self->ninp += take;
    return take;
}
static int d_sb_underflow(void *self) { (void)self; return -1; }
static int d_sb_uflow(struct cxx_streambuf *self) {
    if (!self || !self->ninp || self->ninp >= self->einp) return -1;
    return (unsigned char)*self->ninp++;
}
static int d_sb_pbackfail(void *self, int c) { (void)self; (void)c; return -1; }
static long d_sb_xsputn(struct cxx_streambuf *self, const char *s, long n) {
    if (!self || !s || n <= 0) return 0;
    long written = 0;
    while (written < n) {
        if (self->nout && self->eout && self->nout < self->eout) {
            long room = self->eout - self->nout;
            long chunk = (n - written) < room ? (n - written) : room;
            memcpy(self->nout, s + written, (size_t)chunk);
            self->nout += chunk;
            written += chunk;
        } else {
            /* Call virtual overflow(int) at vtable index 13. */
            if (!self->vptr) break;
            int (*overflow_fn)(void *, int) = (int (*)(void *, int))self->vptr[13];
            if (!overflow_fn || overflow_fn(self, (unsigned char)s[written]) == -1) break;
            written++;
        }
    }
    return written;
}
static int d_sb_overflow(void *self, int c) { (void)self; (void)c; return -1; }

DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE4syncEv", d_sb_sync);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE5imbueERKNS_6localeE", d_sb_imbue);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE5uflowEv", d_sb_uflow);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6setbufEPcl", d_sb_setbuf);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6xsgetnEPcl", d_sb_xsgetn);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6xsputnEPKcl", d_sb_xsputn);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE9showmanycEv", d_sb_showmanyc);

/* RTTI & vtables */
static void *d_si_typeinfo_vtable[8] = { NULL, NULL };
DX_EXPORT("__ZTVN10__cxxabiv120__si_class_type_infoE", d_si_typeinfo_vtable);

static struct { void *vptr; const char *name; } d_ti_streambuf = {
    &d_si_typeinfo_vtable[2], "NSt3__115basic_streambufIcNS_11char_traitsIcEEEE"
};
static struct { void *vptr; const char *name; } d_ti_ostream = {
    &d_si_typeinfo_vtable[2], "NSt3__113basic_ostreamIcNS_11char_traitsIcEEEE"
};
DX_EXPORT("__ZTINSt3__115basic_streambufIcNS_11char_traitsIcEEEE", &d_ti_streambuf);
DX_EXPORT("__ZTINSt3__113basic_ostreamIcNS_11char_traitsIcEEEE", &d_ti_ostream);

static void *d_streambuf_vtable[16] = {
    NULL,
    &d_ti_streambuf,
    (void *)d_sb_dtor,       /* 0: ~basic_streambuf() */
    (void *)d_sb_dtor,       /* 1: ~basic_streambuf() deleting */
    (void *)d_sb_imbue,      /* 2: imbue */
    (void *)d_sb_setbuf,     /* 3: setbuf */
    (void *)d_sb_seekoff,    /* 4: seekoff */
    (void *)d_sb_seekpos,    /* 5: seekpos */
    (void *)d_sb_sync,       /* 6: sync */
    (void *)d_sb_showmanyc,  /* 7: showmanyc */
    (void *)d_sb_xsgetn,     /* 8: xsgetn */
    (void *)d_sb_underflow,  /* 9: underflow */
    (void *)d_sb_uflow,      /* 10: uflow */
    (void *)d_sb_pbackfail,  /* 11: pbackfail */
    (void *)d_sb_xsputn,     /* 12: xsputn */
    (void *)d_sb_overflow,   /* 13: overflow */
};
DX_EXPORT("__ZTVNSt3__115basic_streambufIcNS_11char_traitsIcEEEE", d_streambuf_vtable);

/* basic_ostream<char>: vbase offset to basic_ios is stored at vptr[-3] (i.e. -24 bytes from vptr). */
static struct cxx_ios_base *ostream_ios(void *os) {
    if (!os) return NULL;
    intptr_t *vptr = *(intptr_t **)os;
    if (!vptr) return NULL;
    intptr_t vbase_off = vptr[-3];
    if (vbase_off < 0 || vbase_off > 4096) return NULL;
    return (struct cxx_ios_base *)((char *)os + vbase_off);
}

static void ostream_write(void *os, const char *buf, size_t len) {
    struct cxx_ios_base *ios = ostream_ios(os);
    if (!ios || !ios->rdbuf) return;
    struct cxx_streambuf *sb = ios->rdbuf;
    if (sb->vptr && sb->vptr[12]) {
        long (*xsputn_fn)(void *, const char *, long) = (long (*)(void *, const char *, long))sb->vptr[12];
        xsputn_fn(sb, buf, (long)len);
    }
}

struct cxx_ostream_sentry {
    bool ok;
    void *os;
};
static void d_ostream_sentry_ctor(struct cxx_ostream_sentry *self, void *os) {
    if (self) {
        self->ok = true;
        self->os = os;
    }
}
static void d_ostream_sentry_dtor(struct cxx_ostream_sentry *self) { (void)self; }
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryC1ERS3_", d_ostream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryC2ERS3_", d_ostream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryD1Ev", d_ostream_sentry_dtor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryD2Ev", d_ostream_sentry_dtor);

static void *d_ostream_ls_ptr(void *os, const void *p) {
    char buf[32];
    int n = snprintf(buf, sizeof buf, "%p", p);
    if (n > 0) ostream_write(os, buf, (size_t)n);
    return os;
}
static void *d_ostream_ls_int(void *os, int v) {
    char buf[32];
    int n = snprintf(buf, sizeof buf, "%d", v);
    if (n > 0) ostream_write(os, buf, (size_t)n);
    return os;
}
/* Narrow floating insertion uses libc++'s fmtflags and the streambuf ABI.
 * The host printf conversion supplies classic num_put formatting; custom
 * guest num_put facets are not currently bridged. */
static bool ostream_write_complete(struct cxx_streambuf *sb, const char *data, size_t n) {
    if (!n) return true;
    if (!sb || !sb->vptr || !sb->vptr[12]) return false;
    long (*write)(void *, const char *, long) = (void *)sb->vptr[12];
    return write(sb, data, (long)n) == (long)n;
}

static void *d_ostream_ls_double(void *os, double value) {
    struct cxx_ios_base *ios = ostream_ios(os);
    if (!ios || ios->rdstate) return os;
    enum { fixed = 0x4, internal = 0x10, left = 0x20, scientific = 0x100,
           showpoint = 0x400, showpos = 0x800, uppercase = 0x4000 };
    unsigned flags = ios->fmtflags;
    unsigned floating = flags & (fixed | scientific);
    int precision = ios->precision < 0 ? 6 :
        ios->precision > INT_MAX ? INT_MAX : (int)ios->precision;
    char fmt[8] = "%";
    size_t i = 1;
    if (flags & showpos) fmt[i++] = '+';
    if (flags & showpoint) fmt[i++] = '#';
    if (floating != (fixed | scientific)) { fmt[i++] = '.'; fmt[i++] = '*'; }
    char spec = floating == fixed ? 'f' : floating == scientific ? 'e' :
        floating == (fixed | scientific) ? 'a' : 'g';
    fmt[i++] = flags & uppercase ? (char)(spec - ('a' - 'A')) : spec;
    fmt[i] = 0;
    char *data = NULL;
    int len = floating == (fixed | scientific) ? asprintf(&data, fmt, value) :
        asprintf(&data, fmt, precision, value);
    if (len < 0) { ios->rdstate |= 1u; return os; }

    struct cxx_streambuf *sb = ios->rdbuf;
    int64_t width = ios->width;
    ios->width = 0;
    long pad = width > len ? width - len : 0;
    size_t prefix = 0;
    if (pad && (flags & internal) && !(flags & left)) {
        if (data[0] == '+' || data[0] == '-') prefix++;
        if ((size_t)len >= prefix + 2 && data[prefix] == '0' &&
            (data[prefix + 1] == 'x' || data[prefix + 1] == 'X')) prefix += 2;
    }
    bool ok = ostream_write_complete(sb, data, (flags & left) ? (size_t)len : prefix);
    if (pad && ok) {
        /* ios_base has ten additional pointer/size fields after loc,
         * followed by basic_ios::tie and basic_ios<char>::fill (int_type). */
        int fill;
        memcpy(&fill, (char *)ios + sizeof(*ios) + 11 * sizeof(void *), sizeof fill);
        char padding[128];
        memset(padding, fill == -1 ? ' ' : (unsigned char)fill, sizeof padding);
        while (pad && ok) {
            size_t n = pad > (long)sizeof padding ? sizeof padding : (size_t)pad;
            ok = ostream_write_complete(sb, padding, n);
            pad -= (long)n;
        }
    }
    if (!(flags & left) && ok)
        ok = ostream_write_complete(sb, data + prefix, (size_t)len - prefix);
    if (!ok) ios->rdstate |= 1u;
    free(data);
    return os;
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEd", d_ostream_ls_double);
static void *d_ostream_ls_float(void *os, float value) { return d_ostream_ls_double(os, value); }
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEf", d_ostream_ls_float);

static void *d_ostream_ls_ull(void *os, unsigned long long v) {
    char buf[32];
    int n = snprintf(buf, sizeof buf, "%llu", v);
    if (n > 0) ostream_write(os, buf, (size_t)n);
    return os;
}
static void *d_ostream_ls_uint(void *os, unsigned int v) {
    char buf[32];
    int n = snprintf(buf, sizeof buf, "%u", v);
    if (n > 0) ostream_write(os, buf, (size_t)n);
    return os;
}
static void *d_ostream_write_fn(void *os, const char *s, long n) {
    if (s && n > 0) ostream_write(os, s, (size_t)n);
    return os;
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEPKv", d_ostream_ls_ptr);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEi", d_ostream_ls_int);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEj", d_ostream_ls_uint);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEy", d_ostream_ls_ull);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE5writeEPKcl", d_ostream_write_fn);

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
    (void)self; (void)token;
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

static void d_ostream_dtor(void *self) { (void)self; }
static void d_ostream_dtor_del(void *self) { free(self); }
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED0Ev", d_ostream_dtor_del);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED1Ev", d_ostream_dtor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED2Ev", d_ostream_dtor);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_ostreamIcNS_11char_traitsIcEEED0Ev", d_ostream_dtor_del);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_ostreamIcNS_11char_traitsIcEEED1Ev", d_ostream_dtor);

/* ---- std::__1::basic_istream<char> & basic_iostream<char> ---- */
static void d_istream_dtor(void *self) { (void)self; }
static void d_istream_dtor_del(void *self) { free(self); }
static void d_istream_sentry_ctor(struct cxx_ostream_sentry *self, void *is, bool noskipws) {
    (void)noskipws;
    if (self) { self->ok = true; self->os = is; }
}
static void *d_istream_read(void *is, char *s, long n) {
    struct cxx_ios_base *ios = ostream_ios(is);
    if (!ios || !ios->rdbuf || !s || n <= 0) return is;
    struct cxx_streambuf *sb = ios->rdbuf;
    long got = 0;
    if (sb->vptr && sb->vptr[8]) {
        long (*xsgetn_fn)(void *, char *, long) = (long (*)(void *, char *, long))sb->vptr[8];
        got = xsgetn_fn(sb, s, n);
    }
    if (got < n) ios->rdstate |= 3u; /* eofbit | failbit */
    return is;
}
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEED0Ev", d_istream_dtor_del);
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEED1Ev", d_istream_dtor);
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEED2Ev", d_istream_dtor);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_istreamIcNS_11char_traitsIcEEED0Ev", d_istream_dtor_del);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_istreamIcNS_11char_traitsIcEEED1Ev", d_istream_dtor);
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEE6sentryC1ERS3_b", d_istream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEE6sentryC2ERS3_b", d_istream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_istreamIcNS_11char_traitsIcEEE4readEPcl", d_istream_read);
DX_EXPORT("__ZNSt3__114basic_iostreamIcNS_11char_traitsIcEEED0Ev", d_istream_dtor_del);
DX_EXPORT("__ZNSt3__114basic_iostreamIcNS_11char_traitsIcEEED1Ev", d_istream_dtor);
DX_EXPORT("__ZNSt3__114basic_iostreamIcNS_11char_traitsIcEEED2Ev", d_istream_dtor);
DX_EXPORT("__ZTv0_n24_NSt3__114basic_iostreamIcNS_11char_traitsIcEEED0Ev", d_istream_dtor_del);
DX_EXPORT("__ZTv0_n24_NSt3__114basic_iostreamIcNS_11char_traitsIcEEED1Ev", d_istream_dtor);

/* ---- std::__1::cout, cerr, clog, cin ---- */

struct cxx_stdio_buf {
    struct cxx_streambuf base;
    FILE **fp;
};
static int d_stdio_sync(struct cxx_stdio_buf *self) {
    if (self && self->fp && *self->fp) fflush(*self->fp);
    return 0;
}
static long d_stdio_xsputn(struct cxx_stdio_buf *self, const char *s, long n) {
    if (!self || !self->fp || !*self->fp || !s || n <= 0) return 0;
    return (long)fwrite(s, 1, (size_t)n, *self->fp);
}
static int d_stdio_overflow(struct cxx_stdio_buf *self, int c) {
    if (!self || !self->fp || !*self->fp) return -1;
    if (c == -1) return fflush(*self->fp) == 0 ? 0 : -1;
    return fputc(c, *self->fp);
}
static void *d_stdio_sb_vtable[16] = {
    NULL,
    &d_ti_streambuf,
    (void *)d_sb_dtor,
    (void *)d_sb_dtor,
    (void *)d_sb_imbue,
    (void *)d_sb_setbuf,
    (void *)d_sb_seekoff,
    (void *)d_sb_seekpos,
    (void *)d_stdio_sync,      /* 6: sync */
    (void *)d_sb_showmanyc,
    (void *)d_sb_xsgetn,
    (void *)d_sb_underflow,
    (void *)d_sb_uflow,
    (void *)d_sb_pbackfail,
    (void *)d_stdio_xsputn,    /* 12: xsputn */
    (void *)d_stdio_overflow,  /* 13: overflow */
};
static struct cxx_stdio_buf d_stdout_buf = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stdout };
static struct cxx_stdio_buf d_stderr_buf = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stderr };
static struct cxx_stdio_buf d_stdin_buf  = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stdin };

/* vbase offset at vptr[-3] == sizeof(void *) == 8 bytes to embedded cxx_ios_base. */
static void *d_std_ostream_vtable[8] = {
    (void *)(intptr_t)sizeof(void *),  /* vptr[-3]: virtual base offset to ios_base */
    (void *)0,                         /* vptr[-2]: offset-to-top */
    &d_ti_ostream,                     /* vptr[-1]: typeinfo */
    (void *)d_ostream_dtor,            /* vptr[0]: ~basic_ostream() */
    (void *)d_ostream_dtor,            /* vptr[1]: ~basic_ostream() deleting */
    NULL, NULL, NULL,
};
struct cxx_std_stream {
    void **vptr;
    struct cxx_ios_base ios;
};
static struct cxx_std_stream d_std_cout = { .vptr = &d_std_ostream_vtable[3], .ios = { .precision = 6, .rdbuf = &d_stdout_buf.base } };
static struct cxx_std_stream d_std_cerr = { .vptr = &d_std_ostream_vtable[3], .ios = { .precision = 6, .rdbuf = &d_stderr_buf.base } };
static struct cxx_std_stream d_std_clog = { .vptr = &d_std_ostream_vtable[3], .ios = { .precision = 6, .rdbuf = &d_stderr_buf.base } };
static struct cxx_std_stream d_std_cin  = { .vptr = &d_std_ostream_vtable[3], .ios = { .precision = 6, .rdbuf = &d_stdin_buf.base } };
DX_EXPORT("__ZNSt3__14coutE", &d_std_cout);
DX_EXPORT("__ZNSt3__14cerrE", &d_std_cerr);
DX_EXPORT("__ZNSt3__14clogE", &d_std_clog);
DX_EXPORT("__ZNSt3__13cinE",  &d_std_cin);

/* ---- C++ exceptions & standard error types ---- */

static void *d_length_error_vtable[6] = { NULL, NULL };
DX_EXPORT("__ZTVSt12length_error", d_length_error_vtable);

static void d_logic_error_ctor(void *self, const char *msg) {
    (void)self; (void)msg;
}
static void d_length_error_dtor(void *self) { (void)self; }
DX_EXPORT("__ZNSt11logic_errorC1EPKc", d_logic_error_ctor);
DX_EXPORT("__ZNSt11logic_errorC2EPKc", d_logic_error_ctor);
DX_EXPORT("__ZNSt12length_errorD1Ev", d_length_error_dtor);
DX_EXPORT("__ZNSt12length_errorD2Ev", d_length_error_dtor);

static void d_throw_system_error(int ev, const char *what) {
    dx_fatal("libc++: system_error(%d): %s", ev, what ? what : "");
}
DX_EXPORT("__ZNSt3__120__throw_system_errorEiPKc", d_throw_system_error);

static void *d___cxa_allocate_exception(size_t sz) {
    return calloc(1, sz + 128);
}
DX_EXPORT("___cxa_allocate_exception", d___cxa_allocate_exception);

static void d___cxa_free_exception(void *p) { free(p); }
DX_EXPORT("___cxa_free_exception", d___cxa_free_exception);

static void d___cxa_throw(void *obj, void *tinfo, void (*dtor)(void *)) {
    (void)obj; (void)tinfo; (void)dtor;
    dx_fatal("libc++abi: uncaught C++ exception");
}
DX_EXPORT("___cxa_throw", d___cxa_throw);

static void *d___cxa_begin_catch(void *ex) { return ex; }
DX_EXPORT("___cxa_begin_catch", d___cxa_begin_catch);

static void d___cxa_end_catch(void) {}
DX_EXPORT("___cxa_end_catch", d___cxa_end_catch);

static int d___gxx_personality_v0(int version, int actions, uint64_t ex_class, void *ex_obj, void *ctx) {
    (void)version; (void)actions; (void)ex_class; (void)ex_obj; (void)ctx;
    return 8; /* _URC_CONTINUE_UNWIND */
}
DX_EXPORT("___gxx_personality_v0", d___gxx_personality_v0);
