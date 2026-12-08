/* libc++ ABI v1 (macOS x86-64) runtime support: std::__1::basic_string<char>,
 * basic_ostream/basic_streambuf/ios_base/locale, thread/this_thread helpers,
 * __sort, and basic Itanium C++ ABI exception/RTTI symbols. */
#define _GNU_SOURCE
#include <errno.h>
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

/* Darwin libc++'s char stringbuf has a streambuf base followed by its
 * string, high-water mark, and open mode. Own the string here rather than
 * passing a guest ABI C++ object to the host's C++ runtime. */
struct cxx_stringbuf {
    struct cxx_streambuf base;
    struct cxx_string text;
    char *highmark;
    uint32_t mode;
};
_Static_assert(sizeof(struct cxx_stringbuf) == 0x68, "Darwin char stringbuf layout");
enum { SS_APP = 1, SS_ATE = 2, SS_IN = 8, SS_OUT = 16 };
struct cxx_darwin_fpos { uint64_t state[16]; int64_t off; };

static size_t sbuf_size(const struct cxx_stringbuf *self) {
    const char *start = str_cdata(&self->text);
    size_t high = self->highmark ? (size_t)(self->highmark - start) : 0;
    size_t put = self->base.nout ? (size_t)(self->base.nout - start) : 0;
    return put > high ? put : high;
}
static size_t sbuf_get(const struct cxx_stringbuf *self) {
    return self->base.ninp ? (size_t)(self->base.ninp - str_cdata(&self->text)) : 0;
}
static void sbuf_positions(struct cxx_stringbuf *self, size_t get, size_t put, size_t len) {
    char *start = str_data(&self->text);
    self->highmark = start + len;
    if (self->mode & SS_IN) {
        self->base.binp = start;
        self->base.ninp = start + get;
        self->base.einp = start + len;
    }
    if (self->mode & SS_OUT) {
        self->base.bout = start;
        self->base.nout = start + put;
        /* Route writes through overflow; ensure the string size, terminator
         * and independent read position agree after each inline sputc. */
        self->base.eout = self->base.nout;
    }
}
static void sbuf_normalize(struct cxx_stringbuf *self) {
    size_t len = sbuf_size(self);
    size_t put = self->base.nout ? self->base.nout - str_data(&self->text) : 0;
    str_set_size(&self->text, len);
    sbuf_positions(self, sbuf_get(self), put, len);
}
static void sbuf_dtor(struct cxx_stringbuf *self) {
    d_cxx_str_dtor(&self->text);
    d_locale_dtor((struct cxx_locale *)&self->base.loc);
    memset(&self->base, 0, sizeof(self->base));
}
static void sbuf_delete(struct cxx_stringbuf *self) { sbuf_dtor(self); free(self); }
static long sbuf_write(struct cxx_stringbuf *self, const char *text, long count) {
    if (!(self->mode & SS_OUT) || count <= 0) return 0;
    size_t len = sbuf_size(self), get = sbuf_get(self);
    char *old = str_data(&self->text);
    size_t put = self->mode & SS_APP ? len : self->base.nout ? (size_t)(self->base.nout - old) : 0;
    if ((size_t)count > (size_t)PTRDIFF_MAX - put - 32) return 0;
    size_t end = put + (size_t)count;
    if (end > str_cap(&self->text)) {
        /* Preserve pointers passed through str/view when replacing text. */
        uintptr_t distance = (uintptr_t)text - (uintptr_t)old;
        str_set_size(&self->text, len);
        str_grow(&self->text, end);
        if (distance < len) text = str_data(&self->text) + distance;
    }
    memmove(str_data(&self->text) + put, text, (size_t)count);
    if (end > len) len = end;
    str_set_size(&self->text, len);
    sbuf_positions(self, get, end, len);
    return count;
}
static int sbuf_overflow(struct cxx_stringbuf *self, int c) {
    if (!(self->mode & SS_OUT)) return -1;
    if (c == -1) return 0;
    char byte = (char)c;
    return sbuf_write(self, &byte, 1) == 1 ? (unsigned char)byte : -1;
}
static int sbuf_underflow(struct cxx_stringbuf *self) {
    if (!(self->mode & SS_IN)) return -1;
    sbuf_normalize(self);
    return self->base.ninp < self->base.einp ? (unsigned char)*self->base.ninp : -1;
}
static int sbuf_uflow(struct cxx_stringbuf *self) {
    int c = sbuf_underflow(self);
    if (c != -1) ++self->base.ninp;
    return c;
}
static long sbuf_read(struct cxx_stringbuf *self, char *out, long n) {
    sbuf_normalize(self);
    return d_sb_xsgetn(&self->base, out, n);
}
static int sbuf_pbackfail(struct cxx_stringbuf *self, int c) {
    if (!(self->mode & SS_IN) || !self->base.ninp || self->base.ninp == self->base.binp) return -1;
    char *prev = self->base.ninp - 1;
    if (c != -1 && !(self->mode & SS_OUT) && (unsigned char)*prev != c) return -1;
    if (c != -1) *prev = (char)c;
    self->base.ninp = prev;
    return c == -1 ? 0 : c;
}
static struct cxx_darwin_fpos sbuf_seekoff(struct cxx_stringbuf *self, long off, int way, int mode) {
    struct cxx_darwin_fpos result = {{0}, -1};
    int which = mode & (SS_IN | SS_OUT);
    if (!which || (self->mode & which) != (unsigned)which) return result;
    sbuf_normalize(self);
    size_t get = sbuf_get(self), len = sbuf_size(self);
    size_t put = self->base.nout ? self->base.nout - str_data(&self->text) : 0;
    size_t base;
    if (way == 0) base = 0;
    else if (way == 1 && which != (SS_IN | SS_OUT)) base = which == SS_IN ? get : put;
    else if (way == 2) base = len;
    else return result;
    int64_t next;
    if (__builtin_add_overflow((int64_t)base, (int64_t)off, &next) || next < 0 || (uint64_t)next > len)
        return result;
    sbuf_positions(self, which & SS_IN ? (size_t)next : get,
                   which & SS_OUT ? (size_t)next : put, len);
    result.off = next;
    return result;
}
static struct cxx_darwin_fpos sbuf_seekpos(struct cxx_stringbuf *self,
                                           struct cxx_darwin_fpos pos, int mode) {
    return sbuf_seekoff(self, pos.off, 0, mode);
}
static struct cxx_string sbuf_str(const struct cxx_stringbuf *self) {
    struct cxx_string result;
    d_str_init_ptr_len(&result, str_cdata(&self->text), sbuf_size(self));
    return result;
}
#define SB_NAME "NSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEEE"
DX_EXPORT("__ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv", sbuf_str);
static const struct { void *vptr; const char *name; void *parent; } d_ti_stringbuf = {
    &d_si_typeinfo_vtable[2], SB_NAME, &d_ti_streambuf
};
static void *d_stringbuf_vtable[] = {
    NULL, (void *)&d_ti_stringbuf,
    (void *)sbuf_dtor, (void *)sbuf_delete, (void *)d_sb_imbue, (void *)d_sb_setbuf,
    (void *)sbuf_seekoff, (void *)sbuf_seekpos, (void *)d_sb_sync, (void *)d_sb_showmanyc,
    (void *)sbuf_read, (void *)sbuf_underflow, (void *)sbuf_uflow, (void *)sbuf_pbackfail,
    (void *)sbuf_write, (void *)sbuf_overflow,
};
DX_EXPORT("__ZTV" SB_NAME, d_stringbuf_vtable);
DX_EXPORT("__ZTI" SB_NAME, &d_ti_stringbuf);
#undef SB_NAME

#define SS_NAME "NSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEEE"
enum { SS_OSTREAM_OFF = 0x10, SS_BUFFER_OFF = 0x18, SS_IOS_OFF = 0x80 };
static void ss_dtor(void *self) {
    sbuf_dtor((struct cxx_stringbuf *)((char *)self + SS_BUFFER_OFF));
    d_basic_ios_dtor((char *)self + SS_IOS_OFF);
}
static void ss_delete(void *self) { ss_dtor(self); free(self); }
static void ss_os_dtor(void *self) { ss_dtor((char *)self - SS_OSTREAM_OFF); }
static void ss_os_delete(void *self) { ss_delete((char *)self - SS_OSTREAM_OFF); }
static void ss_ios_dtor(void *self) { ss_dtor((char *)self - SS_IOS_OFF); }
static void ss_ios_delete(void *self) { ss_delete((char *)self - SS_IOS_OFF); }
/* The primary basic_istream, secondary basic_ostream and virtual basic_ios
 * address points. The constructor's VTT contains construction address
 * points as well as the final secondary address points. */
static void *d_ti_ss[3] = { &d_si_typeinfo_vtable[2], (void *)SS_NAME, NULL };
static void *d_ss_vtable[] = {
    (void *)SS_IOS_OFF, NULL, d_ti_ss, (void *)ss_dtor, (void *)ss_delete,
    (void *)(SS_IOS_OFF - SS_OSTREAM_OFF), (void *)(intptr_t)-SS_OSTREAM_OFF,
    d_ti_ss, (void *)ss_os_dtor, (void *)ss_os_delete,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF,
    d_ti_ss, (void *)ss_ios_dtor, (void *)ss_ios_delete,
};
static const char d_tn_iostream[] = "NSt3__114basic_iostreamIcNS_11char_traitsIcEEEE";
static const char d_tn_istream[] = "NSt3__113basic_istreamIcNS_11char_traitsIcEEEE";
static void *d_ti_iostream[] = { &d_si_typeinfo_vtable[2], (void *)d_tn_iostream, NULL };
static void *d_ti_istream[] = { &d_si_typeinfo_vtable[2], (void *)d_tn_istream, NULL };
static void *ss_io_build[] = {
    (void *)SS_IOS_OFF, NULL, d_ti_iostream, NULL, NULL,
    (void *)(SS_IOS_OFF - SS_OSTREAM_OFF), (void *)(intptr_t)-SS_OSTREAM_OFF, d_ti_iostream, NULL, NULL,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF, d_ti_iostream, NULL, NULL,
};
static void *ss_i_build[] = {
    (void *)SS_IOS_OFF, NULL, d_ti_istream, NULL, NULL,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF, d_ti_istream, NULL, NULL,
};
static void *ss_o_build[] = {
    (void *)(SS_IOS_OFF - SS_OSTREAM_OFF), NULL, &d_ti_ostream, NULL, NULL,
    (void *)(intptr_t)(SS_OSTREAM_OFF - SS_IOS_OFF), (void *)(intptr_t)(SS_OSTREAM_OFF - SS_IOS_OFF),
    &d_ti_ostream, NULL, NULL,
};
static void **d_ss_vtt[] = {
    &d_ss_vtable[3], &ss_io_build[3], &ss_i_build[3], &ss_i_build[8],
    &ss_o_build[3], &ss_o_build[8], &ss_io_build[13], &ss_io_build[8], &d_ss_vtable[13], &d_ss_vtable[8],
};
DX_EXPORT("__ZTV" SS_NAME, d_ss_vtable);
DX_EXPORT("__ZTT" SS_NAME, d_ss_vtt);
DX_EXPORT("__ZTI" SS_NAME, d_ti_ss);
DX_EXPORT("__ZNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev", ss_dtor);
#undef SS_NAME

/* Darwin uses 128-byte mbstate_t slots in filebuf, unlike glibc. The guest
 * observes __file_ inline (is_open), so do not use a host C++ filebuf. */
struct cxx_filebuf {
    struct cxx_streambuf base;
    char ext_region[0x38];
    FILE *file;
    void *codecvt;
    uint64_t state[16], last_state[16];
    uint32_t mode, current_mode;
    uint64_t reserved;
};
_Static_assert(offsetof(struct cxx_filebuf, file) == 0x78, "Darwin filebuf __file_ offset");
_Static_assert(sizeof(struct cxx_filebuf) == 0x198, "Darwin char filebuf extent");
enum { FB_BINARY = 4, FB_TRUNC = 32, FB_NOREPLACE = 64 };
static void *d_filebuf_vtable[16];

static int filebuf_unread(struct cxx_filebuf *self) {
    if (!self->base.ninp || self->base.ninp >= self->base.einp) return 0;
    if (fseeko(self->file, self->base.ninp - self->base.einp, SEEK_CUR) != 0) return -1;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return 0;
}
static int filebuf_sync(struct cxx_filebuf *self) {
    if (!self->file) return -1;
    if (filebuf_unread(self) != 0) return -1;
    return (self->mode & SS_OUT) ? fflush(self->file) : 0;
}
static int filebuf_underflow(struct cxx_filebuf *self) {
    if (!self->file || !(self->mode & SS_IN)) return -1;
    if (self->base.ninp && self->base.ninp < self->base.einp) return (unsigned char)*self->base.ninp;
    int c = fgetc(self->file);
    if (c == EOF) return -1;
    self->ext_region[0] = (char)c;
    self->base.binp = self->base.ninp = self->ext_region;
    self->base.einp = self->ext_region + 1;
    return (unsigned char)c;
}
static int filebuf_uflow(struct cxx_filebuf *self) {
    int c = filebuf_underflow(self);
    if (c != -1) ++self->base.ninp;
    return c;
}
static int filebuf_pback(struct cxx_filebuf *self, int c) {
    if (!self->file || !(self->mode & SS_IN) ||
        self->base.ninp != self->base.einp || !self->base.binp) return -1;
    if (c != -1 && (unsigned char)*self->base.binp != c) return -1;
    self->base.ninp = self->base.binp;
    return (unsigned char)*self->base.ninp;
}
static long filebuf_read(struct cxx_filebuf *self, char *out, long n) {
    if (!self->file || !(self->mode & SS_IN) || n <= 0) return 0;
    long pending = d_sb_xsgetn(&self->base, out, n);
    size_t more = fread(out + pending, 1, (size_t)(n - pending), self->file);
    if (more) {
        self->ext_region[0] = out[pending + more - 1];
        self->base.binp = self->ext_region;
        self->base.ninp = self->base.einp = self->ext_region + 1;
    }
    return pending + (long)more;
}
static long filebuf_write(struct cxx_filebuf *self, const char *in, long n) {
    if (!self->file || !(self->mode & SS_OUT) || n <= 0 || filebuf_unread(self) != 0) return 0;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return (long)fwrite(in, 1, (size_t)n, self->file);
}
static int filebuf_overflow(struct cxx_filebuf *self, int c) {
    if (c == -1) return filebuf_sync(self) == 0 ? 0 : -1;
    char byte = (char)c;
    return filebuf_write(self, &byte, 1) == 1 ? (unsigned char)c : -1;
}
static struct cxx_darwin_fpos filebuf_seekoff(struct cxx_filebuf *self, long off, int way, int which) {
    struct cxx_darwin_fpos pos = {{0}, -1};
    if (!self->file || !(which & self->mode & (SS_IN | SS_OUT)) || way < 0 || way > 2 ||
        filebuf_sync(self) != 0 ||
        fseeko(self->file, (off_t)off, way == 0 ? SEEK_SET : way == 1 ? SEEK_CUR : SEEK_END) != 0)
        return pos;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    pos.off = ftello(self->file);
    return pos;
}
static struct cxx_darwin_fpos filebuf_seekpos(struct cxx_filebuf *self,
                                             struct cxx_darwin_fpos pos, int which) {
    return filebuf_seekoff(self, pos.off, 0, which);
}
static void filebuf_ctor(struct cxx_filebuf *self) {
    memset(self, 0, sizeof *self);
    self->base.vptr = &d_filebuf_vtable[2];
    d_locale_ctor((struct cxx_locale *)&self->base.loc);
}
static struct cxx_filebuf *filebuf_open(struct cxx_filebuf *self, const char *path, unsigned mode) {
    if (self->file || !path || (mode & ~(SS_APP | SS_ATE | SS_IN | SS_OUT | FB_BINARY | FB_TRUNC | FB_NOREPLACE)))
        return NULL;
    const char *how;
    switch (mode & ~(SS_ATE | FB_BINARY)) {
    case SS_IN: how = "rb"; break;
    case SS_OUT: case SS_OUT | FB_TRUNC: how = "wb"; break;
    case SS_IN | SS_OUT: how = "r+b"; break;
    case SS_IN | SS_OUT | FB_TRUNC: how = "w+b"; break;
    case SS_OUT | FB_NOREPLACE: case SS_OUT | FB_TRUNC | FB_NOREPLACE: how = "wbx"; break;
    case SS_IN | SS_OUT | FB_TRUNC | FB_NOREPLACE: how = "w+bx"; break;
    case SS_APP: case SS_OUT | SS_APP: how = "ab"; break;
    case SS_IN | SS_APP: case SS_IN | SS_OUT | SS_APP: how = "a+b"; break;
    default: return NULL;
    }
    char buffer[4096];
    self->file = fopen(dx_path(path, buffer, sizeof buffer), how);
    if (!self->file) return NULL;
    if ((mode & SS_ATE) && fseeko(self->file, 0, SEEK_END) != 0) {
        fclose(self->file);
        self->file = NULL;
        return NULL;
    }
    self->mode = mode | ((mode & SS_APP) ? SS_OUT : 0);
    return self;
}
static struct cxx_filebuf *filebuf_close(struct cxx_filebuf *self) {
    if (!self->file) return NULL;
    int result = fclose(self->file);
    self->file = NULL;
    self->mode = 0;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return result == 0 ? self : NULL;
}
static void filebuf_dtor(struct cxx_filebuf *self) {
    if (self->file) filebuf_close(self);
    d_locale_dtor((struct cxx_locale *)&self->base.loc);
}
static void filebuf_del(struct cxx_filebuf *self) { filebuf_dtor(self); free(self); }
#define FB_NAME "NSt3__113basic_filebufIcNS_11char_traitsIcEEE"
static const struct { void *vptr; const char *name; void *parent; } d_ti_filebuf = {
    &d_si_typeinfo_vtable[2], FB_NAME "E", &d_ti_streambuf
};
static void *d_filebuf_vtable[16] = {
    NULL, (void *)&d_ti_filebuf,
    (void *)filebuf_dtor, (void *)filebuf_del, (void *)d_sb_imbue, (void *)d_sb_setbuf,
    (void *)filebuf_seekoff, (void *)filebuf_seekpos, (void *)filebuf_sync, (void *)d_sb_showmanyc,
    (void *)filebuf_read, (void *)filebuf_underflow, (void *)filebuf_uflow, (void *)filebuf_pback,
    (void *)filebuf_write, (void *)filebuf_overflow,
};
DX_EXPORT("__ZTV" FB_NAME "E", d_filebuf_vtable);
DX_EXPORT("__ZTI" FB_NAME "E", &d_ti_filebuf);
DX_EXPORT("__Z" FB_NAME "C1Ev", filebuf_ctor);
DX_EXPORT("__Z" FB_NAME "C2Ev", filebuf_ctor);
DX_EXPORT("__Z" FB_NAME "D1Ev", filebuf_dtor);
DX_EXPORT("__Z" FB_NAME "D2Ev", filebuf_dtor);
DX_EXPORT("__Z" FB_NAME "4openEPKcj", filebuf_open);
DX_EXPORT("__Z" FB_NAME "5closeEv", filebuf_close);
#undef FB_NAME

/* A single-direction stream has a basic_{i,o}stream primary base and a
 * basic_ios virtual base placed after the full embedded stream buffer. */
#define BUFFER_STREAM(tag, name, cb, bios, parent, destroy_buf, buf_type) \
    static void tag##_dtor(void *s) { destroy_buf((struct buf_type *)((char *)s + cb)); d_basic_ios_dtor((char *)s + bios); } \
    static void tag##_del(void *s) { tag##_dtor(s); free(s); } \
    static void tag##_ios_dtor(void *s) { tag##_dtor((char *)s - bios); } \
    static void tag##_ios_del(void *s) { tag##_del((char *)s - bios); } \
    static void *tag##_ti[] = { &d_si_typeinfo_vtable[2], (void *)(name "E"), (void *)(parent) }; \
    static void *tag##_vt[] = { (void *)(bios), NULL, tag##_ti, tag##_dtor, tag##_del, \
        (void *)(intptr_t)-(bios), (void *)(intptr_t)-(bios), tag##_ti, tag##_ios_dtor, tag##_ios_del }; \
    static void *tag##_base_vt[] = { (void *)(bios), NULL, (void *)(parent), 0, 0, \
        (void *)(intptr_t)-(bios), (void *)(intptr_t)-(bios), (void *)(parent), 0, 0 }; \
    static void **tag##_vtt[] = { &tag##_vt[3], &tag##_base_vt[3], &tag##_base_vt[8], &tag##_vt[8] }; \
    DX_EXPORT("__ZTV" name "E", tag##_vt); \
    DX_EXPORT("__ZTT" name "E", tag##_vtt); \
    DX_EXPORT("__ZTI" name "E", tag##_ti); \
    DX_EXPORT("__Z" name "D1Ev", tag##_dtor)

BUFFER_STREAM(ofs, "NSt3__114basic_ofstreamIcNS_11char_traitsIcEEE", 8, 0x1a0, &d_ti_ostream, filebuf_dtor, cxx_filebuf);
BUFFER_STREAM(ifs, "NSt3__114basic_ifstreamIcNS_11char_traitsIcEEE", 16, 0x1a8, d_ti_istream, filebuf_dtor, cxx_filebuf);
BUFFER_STREAM(oss, "NSt3__119basic_ostringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEE", 8, 0x70, &d_ti_ostream, sbuf_dtor, cxx_stringbuf);
BUFFER_STREAM(iss, "NSt3__119basic_istringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEE", 16, 0x78, d_ti_istream, sbuf_dtor, cxx_stringbuf);
#undef BUFFER_STREAM

static void stream_file_open(void *self, const struct cxx_string *path, unsigned mode,
                             size_t offset, unsigned direction) {
    struct cxx_ios_base *ios = ostream_ios(self);
    if (!ios) return;
    struct cxx_filebuf *file = (struct cxx_filebuf *)((char *)self + offset);
    if (filebuf_open(file, str_cdata(path), mode | direction)) d_ios_base_clear(ios, 0);
    else d_ios_base_clear(ios, ios->rdstate | 2u);
}
static void ofs_open(void *self, const struct cxx_string *path, unsigned mode) {
    stream_file_open(self, path, mode, 8, SS_OUT);
}
static void ifs_open(void *self, const struct cxx_string *path, unsigned mode) {
    stream_file_open(self, path, mode, 16, SS_IN);
}
DX_EXPORT("__ZNSt3__114basic_ofstreamIcNS_11char_traitsIcEEE4openERKNS_12basic_stringIcS2_NS_9allocatorIcEEEEj", ofs_open);
DX_EXPORT("__ZNSt3__114basic_ifstreamIcNS_11char_traitsIcEEE4openERKNS_12basic_stringIcS2_NS_9allocatorIcEEEEj", ifs_open);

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
