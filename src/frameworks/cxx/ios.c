/* libc++ ABI v1 (Darwin x86-64): locale, ctype<char>, ios_base (xalloc,
 * iword/pword), basic_ios<char>, basic_streambuf<char>, basic_stringbuf<char>,
 * basic_filebuf<char>, basic_ostream/istream/iostream, string/file streams,
 * formatted numeric insertion, and standard stream objects (cout/cerr/clog/cin). */
#define _GNU_SOURCE
#include <limits.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "dx_stdio.h"
#include "cxx_internal.h"

/* ---- std::__1::locale & ctype<char> ---- */

static int32_t d_ctype_char_id = 1;
DX_EXPORT("__ZNSt3__15ctypeIcE2idE", &d_ctype_char_id);

struct cxx_locale {
    void *imp;
};
static struct cxx_locale classic_locale = { NULL };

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
/* std::__1::locale has a non-trivial destructor, so x86-64 ABI returns it via hidden sret (%rdi). */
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
static const char d_ts_locale_facet[] = "NSt3__16locale5facetE";
static const struct dx_type_info d_locale_facet_ti = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)d_ts_locale_facet,
};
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
DX_EXPORT("__ZTINSt3__16locale5facetE", &d_locale_facet_ti);

/* ctype<char> facet object matching libc++'s vtable layout:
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
    (void *)d_locale_dtor,            /* 0: ~ctype() */
    (void *)d_locale_dtor,            /* 1: ~ctype() deleting */
    (void *)d_locale_dtor,            /* 2: __on_zero_shared() */
    (void *)d_ctype_do_toupper,       /* 3: do_toupper(char) */
    (void *)d_ctype_do_toupper_range, /* 4: do_toupper(range) */
    (void *)d_ctype_do_tolower,       /* 5: do_tolower(char) */
    (void *)d_ctype_do_tolower_range, /* 6: do_tolower(range) */
    (void *)d_ctype_do_widen,         /* 7: do_widen(char) */
    (void *)d_ctype_do_widen_range,   /* 8: do_widen(range) */
    (void *)d_ctype_do_narrow,        /* 9: do_narrow(char, char) */
    (void *)d_ctype_do_narrow_range,  /* 10: do_narrow(range) */
    NULL, NULL, NULL,
};
static struct {
    void *vptr;
    long shared_owners;
    const uint32_t *table; /* __tab_: read by the inline ctype<char>::is() */
    uint64_t pad[6];
} classic_ctype = { .vptr = &d_ctype_vtable[2] };

static pthread_once_t classic_ctype_once = PTHREAD_ONCE_INIT;
static void classic_ctype_init(void) {
    /* Darwin's classic table is _DefaultRuneLocale.__runetype. */
    const char *runes = dx_registry_lookup("__DefaultRuneLocale");
    if (!runes) dx_fatal("libc++: _DefaultRuneLocale unavailable");
    classic_ctype.table = (const uint32_t *)(runes + 60);
}

static const void *d_locale_use_facet(const struct cxx_locale *self, const void *id) {
    (void)self; (void)id;
    pthread_once(&classic_ctype_once, classic_ctype_init);
    return &classic_ctype;
}
DX_EXPORT("__ZNKSt3__16locale9use_facetERNS0_2idE", d_locale_use_facet);

/* ---- Darwin libc++ ABI v1 ios_base (136 bytes) & basic_ios<char> (152 bytes) ---- */

struct cxx_ios_base {
    void **vptr;        /* 0x00 */
    uint32_t fmtflags;  /* 0x08 */
    uint32_t pad0;      /* 0x0c */
    int64_t precision;  /* 0x10 */
    int64_t width;      /* 0x18 */
    uint32_t rdstate;   /* 0x20 */
    uint32_t exceptions;/* 0x24 */
    void *rdbuf;        /* 0x28 */
    void *loc;          /* 0x30 */
    void *fn;           /* 0x38: event_callback* __fn_ */
    int *index;         /* 0x40: int* __index_ */
    size_t event_size;  /* 0x48 */
    size_t event_cap;   /* 0x50 */
    long *iarray;       /* 0x58: long* __iarray_ */
    size_t iarray_size; /* 0x60 */
    size_t iarray_cap;  /* 0x68 */
    void **parray;      /* 0x70: void** __parray_ */
    size_t parray_size; /* 0x78 */
    size_t parray_cap;  /* 0x80 */
};
_Static_assert(sizeof(struct cxx_ios_base) == 0x88, "Darwin libc++ ios_base is 136 bytes");
_Static_assert(offsetof(struct cxx_ios_base, rdstate) == 0x20, "ios_base::__rdstate_ offset");
_Static_assert(offsetof(struct cxx_ios_base, rdbuf) == 0x28, "ios_base::__rdbuf_ offset");
_Static_assert(offsetof(struct cxx_ios_base, iarray) == 0x58, "ios_base::__iarray_ offset");
_Static_assert(offsetof(struct cxx_ios_base, parray) == 0x70, "ios_base::__parray_ offset");

struct cxx_basic_ios {
    struct cxx_ios_base base; /* 0x00..0x87 */
    void *tie;                /* 0x88 */
    int32_t fill;             /* 0x90 */
    uint32_t pad1;            /* 0x94 */
};
_Static_assert(sizeof(struct cxx_basic_ios) == 0x98, "Darwin libc++ basic_ios<char> is 152 bytes");
_Static_assert(offsetof(struct cxx_basic_ios, tie) == 0x88, "basic_ios::__tie_ offset");
_Static_assert(offsetof(struct cxx_basic_ios, fill) == 0x90, "basic_ios::__fill_ offset");

/* Stream RTTI hierarchy (Itanium C++ ABI). */
static const char d_ts_ios_base[]  = "NSt3__18ios_baseE";
static const char d_ts_basic_ios[] = "NSt3__19basic_iosIcNS_11char_traitsIcEEEE";
static const char d_ts_ostream[]   = "NSt3__113basic_ostreamIcNS_11char_traitsIcEEEE";
static const char d_ts_istream[]   = "NSt3__113basic_istreamIcNS_11char_traitsIcEEEE";
static const char d_ts_iostream[]  = "NSt3__114basic_iostreamIcNS_11char_traitsIcEEEE";
static const char d_ts_streambuf[] = "NSt3__115basic_streambufIcNS_11char_traitsIcEEEE";

static const struct dx_type_info d_ti_ios_base = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)d_ts_ios_base,
};
static const struct dx_si_type_info d_ti_basic_ios = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_basic_ios }, &d_ti_ios_base,
};
struct dx_vmi1_type_info {
    struct dx_type_info base;
    unsigned flags;
    unsigned count;
    struct dx_vmi_base_info bases[1];
};
struct dx_vmi2_type_info {
    struct dx_type_info base;
    unsigned flags;
    unsigned count;
    struct dx_vmi_base_info bases[2];
};
/* Virtual base offset slot for basic_ios in basic_{i,o}stream vtables is at vptr[-3] (-24 bytes). */
#define VBASE_IOS_FLAGS ((intptr_t)((uintptr_t)(intptr_t)-24 << DX_VMI_OFFSET_SHIFT) | DX_VMI_BASE_VIRTUAL | DX_VMI_BASE_PUBLIC)
static const struct dx_vmi1_type_info d_ti_ostream = {
    { &dx_cxx_vmi_typeinfo_vtable[2], (uintptr_t)d_ts_ostream },
    0u, 1u,
    { { &d_ti_basic_ios.base, VBASE_IOS_FLAGS } },
};
static const struct dx_vmi1_type_info d_ti_istream = {
    { &dx_cxx_vmi_typeinfo_vtable[2], (uintptr_t)d_ts_istream },
    0u, 1u,
    { { &d_ti_basic_ios.base, VBASE_IOS_FLAGS } },
};
static const struct dx_vmi2_type_info d_ti_iostream = {
    { &dx_cxx_vmi_typeinfo_vtable[2], (uintptr_t)d_ts_iostream },
    DX_VMI_DIAMOND, 2u,
    {
        { &d_ti_istream.base, ((intptr_t)0  << DX_VMI_OFFSET_SHIFT) | DX_VMI_BASE_PUBLIC },
        { &d_ti_ostream.base, ((intptr_t)16 << DX_VMI_OFFSET_SHIFT) | DX_VMI_BASE_PUBLIC },
    },
};
static const struct dx_type_info d_ti_streambuf = {
    &dx_cxx_class_typeinfo_vtable[2], (uintptr_t)d_ts_streambuf,
};
#undef VBASE_IOS_FLAGS

DX_EXPORT("__ZTINSt3__18ios_baseE", &d_ti_ios_base);
DX_EXPORT("__ZTINSt3__19basic_iosIcNS_11char_traitsIcEEEE", &d_ti_basic_ios);
DX_EXPORT("__ZTINSt3__113basic_ostreamIcNS_11char_traitsIcEEEE", &d_ti_ostream);
DX_EXPORT("__ZTINSt3__113basic_istreamIcNS_11char_traitsIcEEEE", &d_ti_istream);
DX_EXPORT("__ZTINSt3__114basic_iostreamIcNS_11char_traitsIcEEEE", &d_ti_iostream);
DX_EXPORT("__ZTINSt3__115basic_streambufIcNS_11char_traitsIcEEEE", &d_ti_streambuf);

/* ---- ios_base methods, xalloc, iword/pword ---- */

static atomic_int next_word_index;

static int d_ios_base_xalloc(void) {
    return atomic_fetch_add_explicit(&next_word_index, 1, memory_order_relaxed);
}
DX_EXPORT("__ZNSt3__18ios_base6xallocEv", d_ios_base_xalloc);

static void d_ios_base_init(struct cxx_ios_base *self, void *sb) {
    if (!self) return;
    /* Preserve vptr at offset 0x00; initialize every ios_base data field. */
    self->fmtflags    = CXX_IOS_DEC | CXX_IOS_SKIPWS;
    self->pad0        = 0;
    self->precision   = 6;
    self->width       = 0;
    self->rdstate     = sb ? CXX_IOS_GOODBIT : CXX_IOS_BADBIT;
    self->exceptions  = CXX_IOS_GOODBIT;
    self->rdbuf       = sb;
    self->loc         = NULL;
    self->fn          = NULL;
    self->index       = NULL;
    self->event_size  = 0;
    self->event_cap   = 0;
    self->iarray      = NULL;
    self->iarray_size = 0;
    self->iarray_cap  = 0;
    self->parray      = NULL;
    self->parray_size = 0;
    self->parray_cap  = 0;
}
DX_EXPORT("__ZNSt3__18ios_base4initEPv", d_ios_base_init);

static void d_ios_base_clear(struct cxx_ios_base *self, uint32_t state) {
    if (self) self->rdstate = self->rdbuf ? state : (state | CXX_IOS_BADBIT);
}
DX_EXPORT("__ZNSt3__18ios_base5clearEj", d_ios_base_clear);

static void d_ios_base_set_badbit(struct cxx_ios_base *self) {
    if (self) self->rdstate |= CXX_IOS_BADBIT;
}
DX_EXPORT("__ZNSt3__18ios_base33__set_badbit_and_consider_rethrowEv", d_ios_base_set_badbit);

static struct cxx_locale *d_ios_base_getloc(struct cxx_locale *ret, const struct cxx_ios_base *self) {
    if (ret) ret->imp = self ? self->loc : NULL;
    return ret;
}
DX_EXPORT("__ZNKSt3__18ios_base6getlocEv", d_ios_base_getloc);

static struct cxx_locale *d_ios_base_imbue(struct cxx_locale *ret, struct cxx_ios_base *self,
                                           const struct cxx_locale *loc) {
    void *prev = self ? self->loc : NULL;
    if (self) self->loc = loc ? loc->imp : NULL;
    if (ret) ret->imp = prev;
    return ret;
}
DX_EXPORT("__ZNSt3__18ios_base5imbueERKNS_6localeE", d_ios_base_imbue);

static void *grow_ios_words(void *old, size_t *cap, size_t *size, size_t need, size_t width) {
    if (need > *cap) {
        size_t next = *cap ? *cap : 8;
        while (next < need) {
            if (next > SIZE_MAX / 2) { next = need; break; }
            next *= 2;
        }
        if (next > SIZE_MAX / width) return NULL;
        void *p = realloc(old, next * width);
        if (!p) return NULL;
        memset((char *)p + *cap * width, 0, (next - *cap) * width);
        old = p;
        *cap = next;
    }
    if (need > *size) *size = need;
    return old;
}

static long *d_ios_base_iword(struct cxx_ios_base *self, int index) {
    if (self && index >= 0) {
        long *words = grow_ios_words(self->iarray, &self->iarray_cap, &self->iarray_size,
                                     (size_t)index + 1, sizeof *words);
        if (words) {
            self->iarray = words;
            return &words[index];
        }
    }
    if (self) self->rdstate |= CXX_IOS_BADBIT;
    static _Thread_local long error_iword;
    error_iword = 0;
    return &error_iword;
}
DX_EXPORT("__ZNSt3__18ios_base5iwordEi", d_ios_base_iword);

static void **d_ios_base_pword(struct cxx_ios_base *self, int index) {
    if (self && index >= 0) {
        void **words = grow_ios_words(self->parray, &self->parray_cap, &self->parray_size,
                                      (size_t)index + 1, sizeof *words);
        if (words) {
            self->parray = words;
            return &words[index];
        }
    }
    if (self) self->rdstate |= CXX_IOS_BADBIT;
    static _Thread_local void *error_pword;
    error_pword = NULL;
    return &error_pword;
}
DX_EXPORT("__ZNSt3__18ios_base5pwordEi", d_ios_base_pword);

static void d_ios_base_dtor(struct cxx_ios_base *self) {
    if (!self) return;
    free(self->fn);
    free(self->index);
    free(self->iarray);
    free(self->parray);
    self->fn          = NULL;
    self->index       = NULL;
    self->event_size  = 0;
    self->event_cap   = 0;
    self->iarray      = NULL;
    self->iarray_size = 0;
    self->iarray_cap  = 0;
    self->parray      = NULL;
    self->parray_size = 0;
    self->parray_cap  = 0;
}
static void d_ios_base_dtor_del(struct cxx_ios_base *self) {
    d_ios_base_dtor(self);
    free(self);
}
DX_EXPORT("__ZNSt3__18ios_baseD0Ev", d_ios_base_dtor_del);
DX_EXPORT("__ZNSt3__18ios_baseD1Ev", d_ios_base_dtor);
DX_EXPORT("__ZNSt3__18ios_baseD2Ev", d_ios_base_dtor);

static void d_basic_ios_dtor(struct cxx_ios_base *self) {
    d_ios_base_dtor(self);
}
static void d_basic_ios_dtor_del(struct cxx_ios_base *self) {
    d_basic_ios_dtor(self);
    free(self);
}
DX_EXPORT("__ZNSt3__19basic_iosIcNS_11char_traitsIcEEED0Ev", d_basic_ios_dtor_del);
DX_EXPORT("__ZNSt3__19basic_iosIcNS_11char_traitsIcEEED1Ev", d_basic_ios_dtor);
DX_EXPORT("__ZNSt3__19basic_iosIcNS_11char_traitsIcEEED2Ev", d_basic_ios_dtor);

/* ---- Darwin libc++ std::__1::fpos<mbstate_t> (136 bytes) & basic_streambuf<char> (64 bytes) ---- */

struct cxx_darwin_fpos {
    uint64_t state[16]; /* 128-byte Darwin mbstate_t */
    int64_t off;        /* streamoff */
};
_Static_assert(sizeof(struct cxx_darwin_fpos) == 136, "Darwin libc++ fpos<mbstate_t> is 136 bytes");

struct cxx_streambuf {
    void **vptr;
    void *loc;
    char *binp, *ninp, *einp;
    char *bout, *nout, *eout;
};
_Static_assert(sizeof(struct cxx_streambuf) == 64, "Darwin libc++ basic_streambuf<char> is 64 bytes");

static void d_sb_dtor(void *self) { (void)self; }
static void d_sb_dtor_del(void *self) { free(self); }
static void d_sb_imbue(void *self, const void *loc) { (void)self; (void)loc; }
static void *d_sb_setbuf(void *self, char *s, long n) { (void)s; (void)n; return self; }
static struct cxx_darwin_fpos d_sb_seekoff(void *self, long off, int way, int which) {
    (void)self; (void)off; (void)way; (void)which;
    struct cxx_darwin_fpos pos = { { 0 }, -1 };
    return pos;
}
static struct cxx_darwin_fpos d_sb_seekpos(void *self, struct cxx_darwin_fpos pos, int which) {
    (void)self; (void)pos; (void)which;
    struct cxx_darwin_fpos fail = { { 0 }, -1 };
    return fail;
}
static int d_sb_sync(void *self) { (void)self; return 0; }
static long d_sb_showmanyc(void *self) { (void)self; return 0; }
static int d_sb_underflow(void *self) { (void)self; return -1; }
static int d_sb_uflow(struct cxx_streambuf *self) {
    if (!self) return -1;
    if (!self->ninp || self->ninp >= self->einp) {
        /* Call virtual underflow() at vtable slot 9. */
        if (!self->vptr || ((int (*)(void *))self->vptr[9])(self) == -1) return -1;
        if (!self->ninp || self->ninp >= self->einp) return -1;
    }
    return (unsigned char)*self->ninp++;
}
static long d_sb_xsgetn(struct cxx_streambuf *self, char *s, long n) {
    if (!self || !s) return 0;
    long done = 0;
    while (done < n) {
        long avail = self->ninp && self->ninp < self->einp ? self->einp - self->ninp : 0;
        if (avail) {
            long take = n - done < avail ? n - done : avail;
            memcpy(s + done, self->ninp, (size_t)take);
            self->ninp += take;
            done += take;
        } else {
            /* Call virtual uflow() at vtable slot 10. */
            int c = self->vptr ? ((int (*)(void *))self->vptr[10])(self) : -1;
            if (c == -1) break;
            s[done++] = (char)c;
        }
    }
    return done;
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
            /* Call virtual overflow(int) at vtable slot 13. */
            if (!self->vptr) break;
            int (*overflow_fn)(void *, int) = (int (*)(void *, int))self->vptr[13];
            if (!overflow_fn || overflow_fn(self, (unsigned char)s[written]) == -1) break;
            written++;
        }
    }
    return written;
}
static int d_sb_overflow(void *self, int c) { (void)self; (void)c; return -1; }

static void *d_streambuf_vtable[16] = {
    NULL,
    (void *)&d_ti_streambuf,
    (void *)d_sb_dtor,      /* 0: ~basic_streambuf() */
    (void *)d_sb_dtor_del,  /* 1: ~basic_streambuf() deleting */
    (void *)d_sb_imbue,     /* 2: imbue */
    (void *)d_sb_setbuf,    /* 3: setbuf */
    (void *)d_sb_seekoff,   /* 4: seekoff */
    (void *)d_sb_seekpos,   /* 5: seekpos */
    (void *)d_sb_sync,      /* 6: sync */
    (void *)d_sb_showmanyc, /* 7: showmanyc */
    (void *)d_sb_xsgetn,    /* 8: xsgetn */
    (void *)d_sb_underflow, /* 9: underflow */
    (void *)d_sb_uflow,     /* 10: uflow */
    (void *)d_sb_pbackfail, /* 11: pbackfail */
    (void *)d_sb_xsputn,    /* 12: xsputn */
    (void *)d_sb_overflow,  /* 13: overflow */
};
DX_EXPORT("__ZTVNSt3__115basic_streambufIcNS_11char_traitsIcEEEE", d_streambuf_vtable);

static void d_sb_ctor(struct cxx_streambuf *self) {
    *self = (struct cxx_streambuf){ .vptr = &d_streambuf_vtable[2] };
}
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEEC1Ev", d_sb_ctor);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEEC2Ev", d_sb_ctor);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEED0Ev", d_sb_dtor_del);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEED1Ev", d_sb_dtor);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEED2Ev", d_sb_dtor);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE4syncEv", d_sb_sync);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE5imbueERKNS_6localeE", d_sb_imbue);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE5uflowEv", d_sb_uflow);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6setbufEPcl", d_sb_setbuf);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6xsgetnEPcl", d_sb_xsgetn);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE6xsputnEPKcl", d_sb_xsputn);
DX_EXPORT("__ZNSt3__115basic_streambufIcNS_11char_traitsIcEEE9showmanycEv", d_sb_showmanyc);

/* ---- basic_ostream<char>, basic_istream<char>, basic_iostream<char> ---- */

/* Virtual base offset to basic_ios<char> is stored at vptr[-3] (-24 bytes). */
static struct cxx_basic_ios *stream_basic_ios(void *stream) {
    if (!stream) return NULL;
    intptr_t *vptr = *(intptr_t **)stream;
    if (!vptr) return NULL;
    intptr_t vbase_off = vptr[-3];
    if (vbase_off < 0 || vbase_off > 4096) return NULL;
    return (struct cxx_basic_ios *)((char *)stream + vbase_off);
}

static bool ostream_write_complete(struct cxx_streambuf *sb, const char *data, size_t n) {
    if (!n) return true;
    if (!sb || !sb->vptr || !sb->vptr[12]) return false;
    long (*xsputn_fn)(void *, const char *, long) = (long (*)(void *, const char *, long))sb->vptr[12];
    return xsputn_fn(sb, data, (long)n) == (long)n;
}

static void ostream_emit_raw(void *os, const char *buf, size_t len) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return;
    if (bios->base.rdstate) {
        bios->base.rdstate |= CXX_IOS_FAILBIT;
        return;
    }
    struct cxx_streambuf *sb = bios->base.rdbuf;
    if (!ostream_write_complete(sb, buf, len)) {
        bios->base.rdstate |= CXX_IOS_BADBIT;
        return;
    }
    if ((bios->base.fmtflags & CXX_IOS_UNITBUF) && sb && sb->vptr && sb->vptr[6]) {
        int (*sync_fn)(void *) = (int (*)(void *))sb->vptr[6];
        if (sync_fn(sb) == -1) bios->base.rdstate |= CXX_IOS_BADBIT;
    }
}

struct cxx_stream_sentry {
    bool ok;
    void *stream;
};
static void d_ostream_sentry_ctor(struct cxx_stream_sentry *self, void *os) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    bool ok = bios && bios->base.rdstate == CXX_IOS_GOODBIT;
    if (bios && !ok) bios->base.rdstate |= CXX_IOS_FAILBIT;
    if (self) {
        self->ok = ok;
        self->stream = os;
    }
}
static void d_ostream_sentry_dtor(struct cxx_stream_sentry *self) {
    if (!self || !self->stream) return;
    struct cxx_basic_ios *bios = stream_basic_ios(self->stream);
    if (bios && (bios->base.fmtflags & CXX_IOS_UNITBUF) && bios->base.rdbuf) {
        struct cxx_streambuf *sb = bios->base.rdbuf;
        if (sb->vptr && sb->vptr[6]) {
            int (*sync_fn)(void *) = (int (*)(void *))sb->vptr[6];
            if (sync_fn(sb) == -1) bios->base.rdstate |= CXX_IOS_BADBIT;
        }
    }
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryC1ERS3_", d_ostream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryC2ERS3_", d_ostream_sentry_ctor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryD1Ev", d_ostream_sentry_dtor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE6sentryD2Ev", d_ostream_sentry_dtor);

/* Formatted floating-point insertion honoring libc++ fmtflags, precision,
 * width, fill character, and stream error bits. */
static void *ostream_insert_formatted(void *os, struct cxx_basic_ios *bios,
                                      const char *data, size_t len) {
    unsigned flags = bios->base.fmtflags;
    unsigned adjust = flags & CXX_IOS_ADJUSTFIELD;
    int64_t width = bios->base.width;
    bios->base.width = 0;

    size_t pad = (width > 0 && (size_t)width > len) ? (size_t)width - len : 0;
    size_t prefix = 0;
    if (pad && adjust == CXX_IOS_INTERNAL) {
        if (len >= 1 && (data[0] == '+' || data[0] == '-')) prefix++;
        if (len >= prefix + 2 && data[prefix] == '0' &&
            (data[prefix + 1] == 'x' || data[prefix + 1] == 'X'))
            prefix += 2;
    }

    struct cxx_streambuf *sb = bios->base.rdbuf;
    bool ok = ostream_write_complete(sb, data, adjust == CXX_IOS_LEFT ? len : prefix);
    if (pad && ok) {
        char fill_ch = bios->fill == -1 ? ' ' : (char)(unsigned char)bios->fill;
        char padding[128];
        memset(padding, (unsigned char)fill_ch, sizeof padding);
        while (pad && ok) {
            size_t n = pad > sizeof padding ? sizeof padding : pad;
            ok = ostream_write_complete(sb, padding, n);
            pad -= n;
        }
    }
    if (adjust != CXX_IOS_LEFT && ok)
        ok = ostream_write_complete(sb, data + prefix, len - prefix);
    if (!ok) {
        bios->base.rdstate |= CXX_IOS_BADBIT;
    } else if ((flags & CXX_IOS_UNITBUF) && sb && sb->vptr && sb->vptr[6]) {
        int (*sync_fn)(void *) = (int (*)(void *))sb->vptr[6];
        if (sync_fn(sb) == -1) bios->base.rdstate |= CXX_IOS_BADBIT;
    }
    return os;
}

static size_t build_float_fmt(char fmt[12], unsigned flags, bool is_long_double, bool *has_prec) {
    unsigned floating = flags & CXX_IOS_FLOATFIELD;
    bool hexfloat = (floating == CXX_IOS_FLOATFIELD);
    size_t i = 0;
    fmt[i++] = '%';
    if (flags & CXX_IOS_SHOWPOS) fmt[i++] = '+';
    if (flags & CXX_IOS_SHOWPOINT) fmt[i++] = '#';
    if (!hexfloat) {
        fmt[i++] = '.';
        fmt[i++] = '*';
    }
    if (is_long_double) fmt[i++] = 'L';
    char spec = floating == CXX_IOS_FIXED ? 'f' :
                floating == CXX_IOS_SCIENTIFIC ? 'e' :
                hexfloat ? 'a' : 'g';
    fmt[i++] = (flags & CXX_IOS_UPPERCASE) ? (char)(spec - ('a' - 'A')) : spec;
    fmt[i] = '\0';
    *has_prec = !hexfloat;
    return i;
}

static void *d_ostream_ls_double(void *os, double value) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return os;
    if (bios->base.rdstate) {
        bios->base.rdstate |= CXX_IOS_FAILBIT;
        return os;
    }
    int precision = bios->base.precision < 0 ? 6 :
                    bios->base.precision > INT_MAX ? INT_MAX : (int)bios->base.precision;
    char fmt[12];
    bool has_prec = true;
    build_float_fmt(fmt, bios->base.fmtflags, false, &has_prec);
    char *data = NULL;
    int len = has_prec ? asprintf(&data, fmt, precision, value)
                       : asprintf(&data, fmt, value);
    if (len < 0 || !data) {
        bios->base.rdstate |= CXX_IOS_BADBIT;
        return os;
    }
    ostream_insert_formatted(os, bios, data, (size_t)len);
    free(data);
    return os;
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEd", d_ostream_ls_double);

static void *d_ostream_ls_float(void *os, float value) {
    return d_ostream_ls_double(os, (double)value);
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEf", d_ostream_ls_float);

static void *d_ostream_ls_ldouble(void *os, long double value) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return os;
    if (bios->base.rdstate) {
        bios->base.rdstate |= CXX_IOS_FAILBIT;
        return os;
    }
    int precision = bios->base.precision < 0 ? 6 :
                    bios->base.precision > INT_MAX ? INT_MAX : (int)bios->base.precision;
    char fmt[12];
    bool has_prec = true;
    build_float_fmt(fmt, bios->base.fmtflags, true, &has_prec);
    char *data = NULL;
    int len = has_prec ? asprintf(&data, fmt, precision, value)
                       : asprintf(&data, fmt, value);
    if (len < 0 || !data) {
        bios->base.rdstate |= CXX_IOS_BADBIT;
        return os;
    }
    ostream_insert_formatted(os, bios, data, (size_t)len);
    free(data);
    return os;
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEe", d_ostream_ls_ldouble);

static void *d_ostream_ls_bool(void *os, bool v) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return os;
    if (bios->base.rdstate) { bios->base.rdstate |= CXX_IOS_FAILBIT; return os; }
    const char *s = (bios->base.fmtflags & CXX_IOS_BOOLALPHA)
                        ? (v ? "true" : "false")
                        : (v ? "1" : "0");
    return ostream_insert_formatted(os, bios, s, strlen(s));
}
static void *d_ostream_ls_ptr(void *os, const void *p) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return os;
    if (bios->base.rdstate) { bios->base.rdstate |= CXX_IOS_FAILBIT; return os; }
    char buf[32];
    int n = snprintf(buf, sizeof buf, "0x%lx", (unsigned long)p);
    return ostream_insert_formatted(os, bios, buf, (size_t)n);
}
/* bits holds the value zero-extended from its own width, as hex and octal
 * output shows it; value is the same number sign-extended when signed. */
static void *ostream_insert_integer(void *os, unsigned long long bits, long long value, bool is_signed) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    if (!bios) return os;
    if (bios->base.rdstate) { bios->base.rdstate |= CXX_IOS_FAILBIT; return os; }
    unsigned flags = bios->base.fmtflags;
    unsigned base = flags & CXX_IOS_BASEFIELD;
    char buf[40];
    int n;
    if (base == CXX_IOS_HEX)
        n = snprintf(buf, sizeof buf,
                     flags & CXX_IOS_SHOWBASE ? (flags & CXX_IOS_UPPERCASE ? "%#llX" : "%#llx")
                                              : (flags & CXX_IOS_UPPERCASE ? "%llX" : "%llx"), bits);
    else if (base == CXX_IOS_OCT)
        n = snprintf(buf, sizeof buf, flags & CXX_IOS_SHOWBASE ? "%#llo" : "%llo", bits);
    else if (is_signed)
        n = snprintf(buf, sizeof buf, flags & CXX_IOS_SHOWPOS ? "%+lld" : "%lld", value);
    else
        n = snprintf(buf, sizeof buf, "%llu", bits);
    return ostream_insert_formatted(os, bios, buf, (size_t)n);
}
#define OSTREAM_INTEGER(tag, type, utype, is_signed)                                    \
    static void *d_ostream_ls_##tag(void *os, type v) {                                 \
        return ostream_insert_integer(os, (utype)v, (long long)v, is_signed);           \
    }
OSTREAM_INTEGER(short, short, unsigned short, true)
OSTREAM_INTEGER(ushort, unsigned short, unsigned short, false)
OSTREAM_INTEGER(int, int, unsigned int, true)
OSTREAM_INTEGER(uint, unsigned int, unsigned int, false)
OSTREAM_INTEGER(long, long, unsigned long, true)
OSTREAM_INTEGER(ulong, unsigned long, unsigned long, false)
OSTREAM_INTEGER(ll, long long, unsigned long long, true)
OSTREAM_INTEGER(ull, unsigned long long, unsigned long long, false)
#undef OSTREAM_INTEGER
static void *d_ostream_put(void *os, char c) {
    ostream_emit_raw(os, &c, 1);
    return os;
}
static void *d_ostream_flush(void *os) {
    struct cxx_basic_ios *bios = stream_basic_ios(os);
    struct cxx_streambuf *sb = bios ? bios->base.rdbuf : NULL;
    if (sb && sb->vptr && ((int (*)(void *))sb->vptr[6])(sb) == -1)
        bios->base.rdstate |= CXX_IOS_BADBIT;
    return os;
}
static void *d_ostream_write_fn(void *os, const char *s, long n) {
    if (s && n > 0) ostream_emit_raw(os, s, (size_t)n);
    return os;
}
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEb", d_ostream_ls_bool);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEPKv", d_ostream_ls_ptr);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEs", d_ostream_ls_short);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEt", d_ostream_ls_ushort);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEi", d_ostream_ls_int);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE3putEc", d_ostream_put);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE5flushEv", d_ostream_flush);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEj", d_ostream_ls_uint);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEl", d_ostream_ls_long);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEm", d_ostream_ls_ulong);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEx", d_ostream_ls_ll);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEElsEy", d_ostream_ls_ull);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEE5writeEPKcl", d_ostream_write_fn);

static void d_ostream_dtor(void *self) { (void)self; }
static void d_ostream_dtor_del(void *self) { free(self); }
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED0Ev", d_ostream_dtor_del);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED1Ev", d_ostream_dtor);
DX_EXPORT("__ZNSt3__113basic_ostreamIcNS_11char_traitsIcEEED2Ev", d_ostream_dtor);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_ostreamIcNS_11char_traitsIcEEED0Ev", d_ostream_dtor_del);
DX_EXPORT("__ZTv0_n24_NSt3__113basic_ostreamIcNS_11char_traitsIcEEED1Ev", d_ostream_dtor);

static void d_istream_dtor(void *self) { (void)self; }
static void d_istream_dtor_del(void *self) { free(self); }
static void d_istream_sentry_ctor(struct cxx_stream_sentry *self, void *is, bool noskipws) {
    struct cxx_basic_ios *bios = stream_basic_ios(is);
    bool ok = bios && bios->base.rdstate == CXX_IOS_GOODBIT;
    if (ok && !noskipws && (bios->base.fmtflags & CXX_IOS_SKIPWS) && bios->base.rdbuf) {
        struct cxx_streambuf *sb = bios->base.rdbuf;
        for (;;) {
            /* sgetc(), then sbumpc(), through virtual underflow() and uflow(). */
            int c = sb->ninp && sb->ninp < sb->einp ? (unsigned char)*sb->ninp
                                                    : ((int (*)(void *))sb->vptr[9])(sb);
            if (c == -1) {
                bios->base.rdstate |= CXX_IOS_EOFBIT;
                ok = false;
                break;
            }
            if (c != ' ' && (c < '\t' || c > '\r')) break;
            if (sb->ninp && sb->ninp < sb->einp) sb->ninp++;
            else ((int (*)(void *))sb->vptr[10])(sb);
        }
    }
    if (bios && !ok) bios->base.rdstate |= CXX_IOS_FAILBIT;
    if (self) {
        self->ok = ok;
        self->stream = is;
    }
}
static void *d_istream_read(void *is, char *s, long n) {
    struct cxx_basic_ios *bios = stream_basic_ios(is);
    if (!bios || !bios->base.rdbuf || !s || n <= 0) return is;
    struct cxx_streambuf *sb = bios->base.rdbuf;
    long got = 0;
    if (sb->vptr && sb->vptr[8]) {
        long (*xsgetn_fn)(void *, char *, long) = (long (*)(void *, char *, long))sb->vptr[8];
        got = xsgetn_fn(sb, s, n);
    }
    /* Store gcount at basic_istream offset 8. */
    *(int64_t *)((char *)is + 8) = got;
    if (got < n) bios->base.rdstate |= (CXX_IOS_EOFBIT | CXX_IOS_FAILBIT);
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

/* ---- Darwin libc++ basic_stringbuf<char> (0x68 bytes) & basic_stringstream ---- */

struct cxx_stringbuf {
    struct cxx_streambuf base; /* 0x00..0x3f */
    struct cxx_string text;    /* 0x40..0x57 */
    char *highmark;            /* 0x58..0x5f */
    uint32_t mode;             /* 0x60..0x63 */
};
_Static_assert(sizeof(struct cxx_stringbuf) == 0x68, "Darwin libc++ basic_stringbuf<char> layout");

static size_t sbuf_size(const struct cxx_stringbuf *self) {
    const char *start = cxx_str_cdata(&self->text);
    size_t high = self->highmark ? (size_t)(self->highmark - start) : 0;
    size_t put = self->base.nout ? (size_t)(self->base.nout - start) : 0;
    return put > high ? put : high;
}
static size_t sbuf_get(const struct cxx_stringbuf *self) {
    return self->base.ninp ? (size_t)(self->base.ninp - cxx_str_cdata(&self->text)) : 0;
}
static void sbuf_positions(struct cxx_stringbuf *self, size_t get, size_t put, size_t len) {
    char *start = cxx_str_data(&self->text);
    self->highmark = start + len;
    if (self->mode & CXX_IOS_IN) {
        self->base.binp = start;
        self->base.ninp = start + get;
        self->base.einp = start + len;
    }
    if (self->mode & CXX_IOS_OUT) {
        self->base.bout = start;
        self->base.nout = start + put;
        /* Route writes through overflow so string size, NUL, and read area stay coherent. */
        self->base.eout = self->base.nout;
    }
}
static void sbuf_normalize(struct cxx_stringbuf *self) {
    size_t len = sbuf_size(self);
    size_t put = self->base.nout ? (size_t)(self->base.nout - cxx_str_data(&self->text)) : 0;
    cxx_str_set_size(&self->text, len);
    sbuf_positions(self, sbuf_get(self), put, len);
}
static void sbuf_dtor(struct cxx_stringbuf *self) {
    dx_cxx_str_dtor(&self->text);
    d_locale_dtor((struct cxx_locale *)&self->base.loc);
    memset(&self->base, 0, sizeof self->base);
}
static void sbuf_delete(struct cxx_stringbuf *self) {
    sbuf_dtor(self);
    free(self);
}
static long sbuf_write(struct cxx_stringbuf *self, const char *text, long count) {
    if (!(self->mode & CXX_IOS_OUT) || count <= 0) return 0;
    size_t len = sbuf_size(self), get = sbuf_get(self);
    char *old = cxx_str_data(&self->text);
    size_t put = (self->mode & CXX_IOS_APP) ? len
                 : (self->base.nout ? (size_t)(self->base.nout - old) : 0);
    if ((size_t)count > (size_t)PTRDIFF_MAX - put - 32) return 0;
    size_t end = put + (size_t)count;
    if (end > cxx_str_cap(&self->text)) {
        uintptr_t distance = (uintptr_t)text - (uintptr_t)old;
        cxx_str_set_size(&self->text, len);
        dx_cxx_str_grow(&self->text, end);
        if (distance < len) text = cxx_str_data(&self->text) + distance;
    }
    memmove(cxx_str_data(&self->text) + put, text, (size_t)count);
    if (end > len) len = end;
    cxx_str_set_size(&self->text, len);
    sbuf_positions(self, get, end, len);
    return count;
}
static int sbuf_overflow(struct cxx_stringbuf *self, int c) {
    if (!(self->mode & CXX_IOS_OUT)) return -1;
    if (c == -1) return 0;
    char byte = (char)c;
    return sbuf_write(self, &byte, 1) == 1 ? (unsigned char)byte : -1;
}
static int sbuf_underflow(struct cxx_stringbuf *self) {
    if (!(self->mode & CXX_IOS_IN)) return -1;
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
    if (!(self->mode & CXX_IOS_IN) || !self->base.ninp || self->base.ninp == self->base.binp)
        return -1;
    char *prev = self->base.ninp - 1;
    if (c != -1 && !(self->mode & CXX_IOS_OUT) && (unsigned char)*prev != c)
        return -1;
    if (c != -1) *prev = (char)c;
    self->base.ninp = prev;
    return c == -1 ? 0 : c;
}
static struct cxx_darwin_fpos sbuf_seekoff(struct cxx_stringbuf *self, long off, int way, int mode) {
    struct cxx_darwin_fpos result = { { 0 }, -1 };
    int which = mode & (int)(CXX_IOS_IN | CXX_IOS_OUT);
    if (!which || (self->mode & (unsigned)which) != (unsigned)which) return result;
    sbuf_normalize(self);
    size_t get = sbuf_get(self), len = sbuf_size(self);
    size_t put = self->base.nout ? (size_t)(self->base.nout - cxx_str_data(&self->text)) : 0;
    size_t base;
    if (way == 0) base = 0;
    else if (way == 1 && which != (int)(CXX_IOS_IN | CXX_IOS_OUT))
        base = (which == (int)CXX_IOS_IN) ? get : put;
    else if (way == 2) base = len;
    else return result;
    int64_t next;
    if (__builtin_add_overflow((int64_t)base, (int64_t)off, &next) || next < 0 || (uint64_t)next > len)
        return result;
    sbuf_positions(self,
                   (which & (int)CXX_IOS_IN)  ? (size_t)next : get,
                   (which & (int)CXX_IOS_OUT) ? (size_t)next : put,
                   len);
    result.off = next;
    return result;
}
static struct cxx_darwin_fpos sbuf_seekpos(struct cxx_stringbuf *self,
                                           struct cxx_darwin_fpos pos, int mode) {
    return sbuf_seekoff(self, pos.off, 0, mode);
}
static struct cxx_string sbuf_str(const struct cxx_stringbuf *self) {
    struct cxx_string result;
    dx_cxx_str_init_ptr_len(&result, cxx_str_cdata(&self->text), sbuf_size(self));
    return result;
}

#define SB_NAME "NSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEEE"
DX_EXPORT("__ZNKSt3__115basic_stringbufIcNS_11char_traitsIcEENS_9allocatorIcEEE3strEv", sbuf_str);
static const char d_ts_stringbuf[] = SB_NAME;
static const struct dx_si_type_info d_ti_stringbuf = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_stringbuf }, &d_ti_streambuf,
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
    d_basic_ios_dtor((struct cxx_ios_base *)((char *)self + SS_IOS_OFF));
}
static void ss_delete(void *self) { ss_dtor(self); free(self); }
static void ss_os_dtor(void *self) { ss_dtor((char *)self - SS_OSTREAM_OFF); }
static void ss_os_delete(void *self) { ss_delete((char *)self - SS_OSTREAM_OFF); }
static void ss_ios_dtor(void *self) { ss_dtor((char *)self - SS_IOS_OFF); }
static void ss_ios_delete(void *self) { ss_delete((char *)self - SS_IOS_OFF); }

static const char d_ts_ss[] = SS_NAME;
static const struct dx_si_type_info d_ti_ss = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_ss }, &d_ti_iostream.base,
};
static void *d_ss_vtable[] = {
    (void *)(intptr_t)SS_IOS_OFF, NULL, (void *)&d_ti_ss, (void *)ss_dtor, (void *)ss_delete,
    (void *)(intptr_t)(SS_IOS_OFF - SS_OSTREAM_OFF), (void *)(intptr_t)-SS_OSTREAM_OFF,
    (void *)&d_ti_ss, (void *)ss_os_dtor, (void *)ss_os_delete,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF,
    (void *)&d_ti_ss, (void *)ss_ios_dtor, (void *)ss_ios_delete,
};
static void *ss_io_build[] = {
    (void *)(intptr_t)SS_IOS_OFF, NULL, (void *)&d_ti_iostream,
    (void *)d_istream_dtor, (void *)d_istream_dtor_del,
    (void *)(intptr_t)(SS_IOS_OFF - SS_OSTREAM_OFF), (void *)(intptr_t)-SS_OSTREAM_OFF,
    (void *)&d_ti_iostream, (void *)d_ostream_dtor, (void *)d_ostream_dtor_del,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF,
    (void *)&d_ti_iostream, (void *)d_istream_dtor, (void *)d_istream_dtor_del,
};
static void *ss_i_build[] = {
    (void *)(intptr_t)SS_IOS_OFF, NULL, (void *)&d_ti_istream,
    (void *)d_istream_dtor, (void *)d_istream_dtor_del,
    (void *)(intptr_t)-SS_IOS_OFF, (void *)(intptr_t)-SS_IOS_OFF,
    (void *)&d_ti_istream, (void *)d_istream_dtor, (void *)d_istream_dtor_del,
};
static void *ss_o_build[] = {
    (void *)(intptr_t)(SS_IOS_OFF - SS_OSTREAM_OFF), NULL, (void *)&d_ti_ostream,
    (void *)d_ostream_dtor, (void *)d_ostream_dtor_del,
    (void *)(intptr_t)(SS_OSTREAM_OFF - SS_IOS_OFF), (void *)(intptr_t)(SS_OSTREAM_OFF - SS_IOS_OFF),
    (void *)&d_ti_ostream, (void *)d_ostream_dtor, (void *)d_ostream_dtor_del,
};
static void **d_ss_vtt[] = {
    &d_ss_vtable[3], &ss_io_build[3], &ss_i_build[3], &ss_i_build[8],
    &ss_o_build[3], &ss_o_build[8], &ss_io_build[13], &ss_io_build[8],
    &d_ss_vtable[13], &d_ss_vtable[8],
};
DX_EXPORT("__ZTV" SS_NAME, d_ss_vtable);
DX_EXPORT("__ZTT" SS_NAME, d_ss_vtt);
DX_EXPORT("__ZTI" SS_NAME, &d_ti_ss);
DX_EXPORT("__ZNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEED0Ev", ss_delete);
DX_EXPORT("__ZNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEED1Ev", ss_dtor);
DX_EXPORT("__ZNSt3__118basic_stringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEED2Ev", ss_dtor);
#undef SS_NAME

/* ---- Darwin libc++ basic_filebuf<char> (0x198 bytes) ---- */

struct cxx_filebuf {
    struct cxx_streambuf base; /* 0x00..0x3f */
    char ext_region[0x38];     /* 0x40..0x77: __extbuf_..__ibs_ */
    d_FILE *file;              /* 0x78: __file_ */
    void *codecvt;             /* 0x80: __cv_ */
    uint64_t state[16];        /* 0x88..0x107: __st_ (Darwin 128-byte mbstate_t) */
    uint64_t last_state[16];   /* 0x108..0x187: __st_last_ */
    uint32_t mode;             /* 0x188: __om_ */
    uint32_t current_mode;     /* 0x18c: __cm_ */
    uint64_t flags_pad;        /* 0x190..0x197: __owns_eb_, __owns_ib_, __always_noconv_, pad */
};
_Static_assert(offsetof(struct cxx_filebuf, file) == 0x78, "Darwin filebuf __file_ offset");
_Static_assert(sizeof(struct cxx_filebuf) == 0x198, "Darwin libc++ basic_filebuf<char> size");

static void *d_filebuf_vtable[16];

static int filebuf_unread(struct cxx_filebuf *self) {
    if (!self->base.ninp || self->base.ninp >= self->base.einp) return 0;
    if (fseeko(dx_file_host(self->file), self->base.ninp - self->base.einp, SEEK_CUR) != 0) return -1;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return 0;
}
static int filebuf_sync(struct cxx_filebuf *self) {
    if (!self->file) return -1;
    if (filebuf_unread(self) != 0) return -1;
    int r = (self->mode & CXX_IOS_OUT) ? fflush(dx_file_host(self->file)) : 0;
    self->current_mode = 0;
    return r;
}
static int filebuf_switch_dir(struct cxx_filebuf *self, uint32_t target) {
    if (self->current_mode == target) return 0;
    if (self->current_mode == CXX_IOS_OUT) {
        if (fflush(dx_file_host(self->file)) != 0) return -1;
    } else if (self->current_mode == CXX_IOS_IN) {
        if (filebuf_unread(self) != 0) return -1;
        if (fseeko(dx_file_host(self->file), 0, SEEK_CUR) != 0) return -1;
    }
    self->current_mode = target;
    return 0;
}
static int filebuf_underflow(struct cxx_filebuf *self) {
    if (!self->file || !(self->mode & CXX_IOS_IN)) return -1;
    if (self->base.ninp && self->base.ninp < self->base.einp) return (unsigned char)*self->base.ninp;
    if (filebuf_switch_dir(self, CXX_IOS_IN) != 0) return -1;
    int c = fgetc(dx_file_host(self->file));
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
    if (!self->file || !(self->mode & CXX_IOS_IN) ||
        self->base.ninp != self->base.einp || !self->base.binp) return -1;
    if (c != -1 && (unsigned char)*self->base.binp != c) return -1;
    self->base.ninp = self->base.binp;
    return (unsigned char)*self->base.ninp;
}
static long filebuf_read(struct cxx_filebuf *self, char *out, long n) {
    if (!self->file || !(self->mode & CXX_IOS_IN) || n <= 0) return 0;
    if (filebuf_switch_dir(self, CXX_IOS_IN) != 0) return 0;
    long pending = 0;
    if (self->base.ninp && self->base.ninp < self->base.einp) out[pending++] = *self->base.ninp++;
    size_t more = dx_file_read(out + pending, 1, (size_t)(n - pending), self->file);
    if (more) {
        self->ext_region[0] = out[pending + more - 1];
        self->base.binp = self->ext_region;
        self->base.ninp = self->base.einp = self->ext_region + 1;
    }
    return pending + (long)more;
}
static long filebuf_write(struct cxx_filebuf *self, const char *in, long n) {
    if (!self->file || !(self->mode & CXX_IOS_OUT) || n <= 0) return 0;
    if (filebuf_switch_dir(self, CXX_IOS_OUT) != 0) return 0;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return (long)dx_file_write(in, 1, (size_t)n, self->file);
}
static int filebuf_overflow(struct cxx_filebuf *self, int c) {
    if (c == -1) return filebuf_sync(self) == 0 ? 0 : -1;
    char byte = (char)c;
    return filebuf_write(self, &byte, 1) == 1 ? (unsigned char)c : -1;
}
static struct cxx_darwin_fpos filebuf_seekoff(struct cxx_filebuf *self, long off, int way, int which) {
    struct cxx_darwin_fpos pos = { { 0 }, -1 };
    if (!self->file || !((unsigned)which & self->mode & (CXX_IOS_IN | CXX_IOS_OUT)) ||
        way < 0 || way > 2 || filebuf_sync(self) != 0 ||
        fseeko(dx_file_host(self->file), (off_t)off, way == 0 ? SEEK_SET : way == 1 ? SEEK_CUR : SEEK_END) != 0)
        return pos;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    pos.off = ftello(dx_file_host(self->file));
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
    const unsigned valid_mask = CXX_IOS_APP | CXX_IOS_ATE | CXX_IOS_BINARY |
                                CXX_IOS_IN | CXX_IOS_OUT | CXX_IOS_TRUNC | CXX_IOS_NOREPLACE;
    if (self->file || !path || (mode & ~valid_mask)) return NULL;
    const char *how;
    switch (mode & ~(CXX_IOS_ATE | CXX_IOS_BINARY)) {
    case CXX_IOS_IN: how = "rb"; break;
    case CXX_IOS_OUT:
    case CXX_IOS_OUT | CXX_IOS_TRUNC: how = "wb"; break;
    case CXX_IOS_IN | CXX_IOS_OUT: how = "r+b"; break;
    case CXX_IOS_IN | CXX_IOS_OUT | CXX_IOS_TRUNC: how = "w+b"; break;
    case CXX_IOS_OUT | CXX_IOS_NOREPLACE:
    case CXX_IOS_OUT | CXX_IOS_TRUNC | CXX_IOS_NOREPLACE: how = "wbx"; break;
    case CXX_IOS_IN | CXX_IOS_OUT | CXX_IOS_TRUNC | CXX_IOS_NOREPLACE: how = "w+bx"; break;
    case CXX_IOS_APP:
    case CXX_IOS_OUT | CXX_IOS_APP: how = "ab"; break;
    case CXX_IOS_IN | CXX_IOS_APP:
    case CXX_IOS_IN | CXX_IOS_OUT | CXX_IOS_APP: how = "a+b"; break;
    default: return NULL;
    }
    char buffer[4096];
    self->file = dx_file_wrap(fopen(dx_path(path, buffer, sizeof buffer), how));
    if (!self->file) return NULL;
    if ((mode & CXX_IOS_ATE) && fseeko(dx_file_host(self->file), 0, SEEK_END) != 0) {
        dx_file_close(self->file);
        self->file = NULL;
        return NULL;
    }
    self->mode = mode | ((mode & CXX_IOS_APP) ? CXX_IOS_OUT : 0);
    self->current_mode = 0;
    return self;
}
static struct cxx_filebuf *filebuf_close(struct cxx_filebuf *self) {
    if (!self->file) return NULL;
    int result = dx_file_close(self->file);
    self->file = NULL;
    self->mode = 0;
    self->current_mode = 0;
    self->base.binp = self->base.ninp = self->base.einp = NULL;
    return result == 0 ? self : NULL;
}
static void filebuf_dtor(struct cxx_filebuf *self) {
    if (self->file) filebuf_close(self);
    d_locale_dtor((struct cxx_locale *)&self->base.loc);
}
static void filebuf_del(struct cxx_filebuf *self) {
    filebuf_dtor(self);
    free(self);
}

#define FB_NAME "NSt3__113basic_filebufIcNS_11char_traitsIcEEE"
static const char d_ts_filebuf[] = FB_NAME "E";
static const struct dx_si_type_info d_ti_filebuf = {
    { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)d_ts_filebuf }, &d_ti_streambuf,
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
DX_EXPORT("__Z" FB_NAME "D0Ev", filebuf_del);
DX_EXPORT("__Z" FB_NAME "D1Ev", filebuf_dtor);
DX_EXPORT("__Z" FB_NAME "D2Ev", filebuf_dtor);
DX_EXPORT("__Z" FB_NAME "4openEPKcj", filebuf_open);
DX_EXPORT("__Z" FB_NAME "5closeEv", filebuf_close);
#undef FB_NAME

/* ---- Single-direction file & string streams (ofstream, ifstream, ostringstream, istringstream) ---- */

#define BUFFER_STREAM(tag, name, cb, bios, parent, base_dtor, base_del, destroy_buf, buf_type) \
    static void tag##_dtor(void *s) {                                                          \
        destroy_buf((struct buf_type *)((char *)s + (cb)));                                    \
        d_basic_ios_dtor((struct cxx_ios_base *)((char *)s + (bios)));                         \
    }                                                                                          \
    static void tag##_del(void *s) { tag##_dtor(s); free(s); }                                 \
    static void tag##_ios_dtor(void *s) { tag##_dtor((char *)s - (bios)); }                    \
    static void tag##_ios_del(void *s) { tag##_del((char *)s - (bios)); }                      \
    static const char tag##_ts[] = name "E";                                                   \
    static const struct dx_si_type_info tag##_ti = {                                           \
        { &dx_cxx_si_typeinfo_vtable[2], (uintptr_t)tag##_ts }, &(parent).base,                \
    };                                                                                         \
    static void *tag##_vt[] = {                                                                \
        (void *)(intptr_t)(bios), NULL, (void *)&tag##_ti,                                     \
        (void *)tag##_dtor, (void *)tag##_del,                                                 \
        (void *)(intptr_t)-(bios), (void *)(intptr_t)-(bios), (void *)&tag##_ti,               \
        (void *)tag##_ios_dtor, (void *)tag##_ios_del,                                         \
    };                                                                                         \
    static void *tag##_base_vt[] = {                                                           \
        (void *)(intptr_t)(bios), NULL, (void *)&(parent),                                     \
        (void *)(base_dtor), (void *)(base_del),                                               \
        (void *)(intptr_t)-(bios), (void *)(intptr_t)-(bios), (void *)&(parent),               \
        (void *)(base_dtor), (void *)(base_del),                                               \
    };                                                                                         \
    static void **tag##_vtt[] = {                                                              \
        &tag##_vt[3], &tag##_base_vt[3], &tag##_base_vt[8], &tag##_vt[8],                      \
    };                                                                                         \
    DX_EXPORT("__ZTV" name "E", tag##_vt);                                                     \
    DX_EXPORT("__ZTT" name "E", tag##_vtt);                                                    \
    DX_EXPORT("__ZTI" name "E", &tag##_ti);                                                    \
    DX_EXPORT("__Z" name "D0Ev", tag##_del);                                                   \
    DX_EXPORT("__Z" name "D1Ev", tag##_dtor);                                                  \
    DX_EXPORT("__Z" name "D2Ev", tag##_dtor)

BUFFER_STREAM(ofs, "NSt3__114basic_ofstreamIcNS_11char_traitsIcEEE", 8, 0x1a0,
              d_ti_ostream, d_ostream_dtor, d_ostream_dtor_del, filebuf_dtor, cxx_filebuf);
BUFFER_STREAM(ifs, "NSt3__114basic_ifstreamIcNS_11char_traitsIcEEE", 16, 0x1a8,
              d_ti_istream, d_istream_dtor, d_istream_dtor_del, filebuf_dtor, cxx_filebuf);
BUFFER_STREAM(oss, "NSt3__119basic_ostringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEE", 8, 0x70,
              d_ti_ostream, d_ostream_dtor, d_ostream_dtor_del, sbuf_dtor, cxx_stringbuf);
BUFFER_STREAM(iss, "NSt3__119basic_istringstreamIcNS_11char_traitsIcEENS_9allocatorIcEEE", 16, 0x78,
              d_ti_istream, d_istream_dtor, d_istream_dtor_del, sbuf_dtor, cxx_stringbuf);
#undef BUFFER_STREAM

static void stream_file_open_cstr(void *self, const char *path, unsigned mode,
                                  size_t offset, unsigned direction) {
    struct cxx_basic_ios *bios = stream_basic_ios(self);
    if (!bios) return;
    struct cxx_filebuf *file = (struct cxx_filebuf *)((char *)self + offset);
    if (filebuf_open(file, path, mode | direction))
        d_ios_base_clear(&bios->base, CXX_IOS_GOODBIT);
    else
        d_ios_base_clear(&bios->base, bios->base.rdstate | CXX_IOS_FAILBIT);
}
static void ofs_open_str(void *self, const struct cxx_string *path, unsigned mode) {
    stream_file_open_cstr(self, path ? cxx_str_cdata(path) : NULL, mode, 8, CXX_IOS_OUT);
}
static void ifs_open_str(void *self, const struct cxx_string *path, unsigned mode) {
    stream_file_open_cstr(self, path ? cxx_str_cdata(path) : NULL, mode, 16, CXX_IOS_IN);
}
static void ofs_open_cstr(void *self, const char *path, unsigned mode) {
    stream_file_open_cstr(self, path, mode, 8, CXX_IOS_OUT);
}
static void ifs_open_cstr(void *self, const char *path, unsigned mode) {
    stream_file_open_cstr(self, path, mode, 16, CXX_IOS_IN);
}
DX_EXPORT("__ZNSt3__114basic_ofstreamIcNS_11char_traitsIcEEE4openERKNS_12basic_stringIcS2_NS_9allocatorIcEEEEj", ofs_open_str);
DX_EXPORT("__ZNSt3__114basic_ifstreamIcNS_11char_traitsIcEEE4openERKNS_12basic_stringIcS2_NS_9allocatorIcEEEEj", ifs_open_str);
DX_EXPORT("__ZNSt3__114basic_ofstreamIcNS_11char_traitsIcEEE4openEPKcj", ofs_open_cstr);
DX_EXPORT("__ZNSt3__114basic_ifstreamIcNS_11char_traitsIcEEE4openEPKcj", ifs_open_cstr);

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
    (void *)&d_ti_streambuf,
    (void *)d_sb_dtor,
    (void *)d_sb_dtor,
    (void *)d_sb_imbue,
    (void *)d_sb_setbuf,
    (void *)d_sb_seekoff,
    (void *)d_sb_seekpos,
    (void *)d_stdio_sync,     /* 6: sync */
    (void *)d_sb_showmanyc,
    (void *)d_sb_xsgetn,
    (void *)d_sb_underflow,
    (void *)d_sb_uflow,
    (void *)d_sb_pbackfail,
    (void *)d_stdio_xsputn,   /* 12: xsputn */
    (void *)d_stdio_overflow, /* 13: overflow */
};
static struct cxx_stdio_buf d_stdout_buf = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stdout };
static struct cxx_stdio_buf d_stderr_buf = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stderr };
static struct cxx_stdio_buf d_stdin_buf  = { { &d_stdio_sb_vtable[2], NULL, NULL, NULL, NULL, NULL, NULL, NULL }, &stdin };

struct cxx_std_ostream {
    void **vptr;
    struct cxx_basic_ios ios;
};
struct cxx_std_istream {
    void **vptr;
    int64_t gcount;
    struct cxx_basic_ios ios;
};

static void *d_std_ostream_vtable[8] = {
    (void *)(intptr_t)offsetof(struct cxx_std_ostream, ios), /* vptr[-3]: vbase offset = 8 */
    (void *)0,                                               /* vptr[-2]: offset-to-top */
    (void *)&d_ti_ostream,                                   /* vptr[-1]: typeinfo */
    (void *)d_ostream_dtor,                                  /* vptr[0]: ~basic_ostream() */
    (void *)d_ostream_dtor,                                  /* vptr[1]: ~basic_ostream() deleting */
    NULL, NULL, NULL,
};
static void *d_std_istream_vtable[8] = {
    (void *)(intptr_t)offsetof(struct cxx_std_istream, ios), /* vptr[-3]: vbase offset = 16 */
    (void *)0,                                               /* vptr[-2]: offset-to-top */
    (void *)&d_ti_istream,                                   /* vptr[-1]: typeinfo */
    (void *)d_istream_dtor,                                  /* vptr[0]: ~basic_istream() */
    (void *)d_istream_dtor,                                  /* vptr[1]: ~basic_istream() deleting */
    NULL, NULL, NULL,
};

static struct cxx_std_ostream d_std_cout = {
    .vptr = &d_std_ostream_vtable[3],
    .ios = {
        .base = {
            .fmtflags = CXX_IOS_DEC | CXX_IOS_SKIPWS,
            .precision = 6,
            .rdbuf = &d_stdout_buf.base,
        },
        .tie = NULL,
        .fill = -1,
    },
};
static struct cxx_std_ostream d_std_cerr = {
    .vptr = &d_std_ostream_vtable[3],
    .ios = {
        .base = {
            .fmtflags = CXX_IOS_DEC | CXX_IOS_SKIPWS | CXX_IOS_UNITBUF,
            .precision = 6,
            .rdbuf = &d_stderr_buf.base,
        },
        .tie = &d_std_cout,
        .fill = -1,
    },
};
static struct cxx_std_ostream d_std_clog = {
    .vptr = &d_std_ostream_vtable[3],
    .ios = {
        .base = {
            .fmtflags = CXX_IOS_DEC | CXX_IOS_SKIPWS,
            .precision = 6,
            .rdbuf = &d_stderr_buf.base,
        },
        .tie = NULL,
        .fill = -1,
    },
};
static struct cxx_std_istream d_std_cin = {
    .vptr = &d_std_istream_vtable[3],
    .gcount = 0,
    .ios = {
        .base = {
            .fmtflags = CXX_IOS_DEC | CXX_IOS_SKIPWS,
            .precision = 6,
            .rdbuf = &d_stdin_buf.base,
        },
        .tie = &d_std_cout,
        .fill = -1,
    },
};
DX_EXPORT("__ZNSt3__14coutE", &d_std_cout);
DX_EXPORT("__ZNSt3__14cerrE", &d_std_cerr);
DX_EXPORT("__ZNSt3__14clogE", &d_std_clog);
DX_EXPORT("__ZNSt3__13cinE",  &d_std_cin);
