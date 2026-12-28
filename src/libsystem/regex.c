/* POSIX regex ABI bridge for Darwin x86-64.
 * Darwin's regex_t is 32 bytes and regmatch_t uses 64-bit regoff_t (16 bytes),
 * whereas glibc's regex_t is 64 bytes and regmatch_t uses 32-bit regoff_t (8
 * bytes). Flag values (notably REG_NOSUB and REG_NEWLINE) and extended error
 * codes also differ. */
#define _GNU_SOURCE
#include <limits.h>
#include <locale.h>
#include <regex.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"

struct dx_regex_host {
    regex_t re;
    int nosub;
};

struct darwin_regex {
    int magic;
    size_t nsub;
    const char *endp;
    struct dx_regex_host *host;
};
_Static_assert(sizeof(struct darwin_regex) == 32, "Darwin regex_t is 32 bytes");

struct darwin_match {
    int64_t so;
    int64_t eo;
};
_Static_assert(sizeof(struct darwin_match) == 16, "Darwin regmatch_t is 16 bytes");

/* Darwin <regex.h> cflags */
enum {
    D_REG_EXTENDED = 0001,
    D_REG_ICASE    = 0002,
    D_REG_NOSUB    = 0004,
    D_REG_NEWLINE  = 0010,
    D_REG_NOSPEC   = 0020,
    D_REG_PEND     = 0040,
};

/* Darwin <regex.h> eflags */
enum {
    D_REG_NOTBOL   = 0001,
    D_REG_NOTEOL   = 0002,
    D_REG_STARTEND = 0004,
};

/* Darwin <regex.h> error codes and sentinel magic */
enum {
    D_REGEX_MAGIC = 0x44525831,
    D_REG_NOMATCH = 1,
    D_REG_BADPAT  = 2,
    D_REG_ECOLLATE = 3,
    D_REG_ECTYPE  = 4,
    D_REG_EESCAPE = 5,
    D_REG_ESUBREG = 6,
    D_REG_EBRACK  = 7,
    D_REG_EPAREN  = 8,
    D_REG_EBRACE  = 9,
    D_REG_BADBR   = 10,
    D_REG_ERANGE  = 11,
    D_REG_ESPACE  = 12,
    D_REG_BADRPT  = 13,
    D_REG_EMPTY   = 14,
    D_REG_ASSERT  = 15,
    D_REG_INVARG  = 16,
    D_REG_ILLSEQ  = 17,
};

static int darwin_regerror(int e) {
    switch (e) {
    case 0:            return 0;
    case REG_NOMATCH:  return D_REG_NOMATCH;
    case REG_BADPAT:   return D_REG_BADPAT;
    case REG_ECOLLATE: return D_REG_ECOLLATE;
    case REG_ECTYPE:   return D_REG_ECTYPE;
    case REG_EESCAPE:  return D_REG_EESCAPE;
    case REG_ESUBREG:  return D_REG_ESUBREG;
    case REG_EBRACK:   return D_REG_EBRACK;
    case REG_EPAREN:   return D_REG_EPAREN;
    case REG_EBRACE:   return D_REG_EBRACE;
    case REG_BADBR:    return D_REG_BADBR;
    case REG_ERANGE:   return D_REG_ERANGE;
    case REG_ESPACE:   return D_REG_ESPACE;
    case REG_BADRPT:   return D_REG_BADRPT;
    default:           return D_REG_BADPAT;
    }
}

static int is_ere_meta(char c) {
    switch (c) {
    case '^': case '$': case '.': case '[': case ']':
    case '(': case ')': case '{': case '}': case '*':
    case '+': case '?': case '|': case '\\':
        return 1;
    default:
        return 0;
    }
}

static char *escape_literal_ere(const char *src, size_t len) {
    if (len > (SIZE_MAX - 1) / 2) return NULL;
    char *escaped = malloc(len * 2 + 1);
    if (!escaped) return NULL;
    size_t j = 0;
    for (size_t i = 0; i < len; i++) {
        if (is_ere_meta(src[i])) escaped[j++] = '\\';
        escaped[j++] = src[i];
    }
    escaped[j] = '\0';
    return escaped;
}

static int d_regcomp(struct darwin_regex *out, const char *pattern, int flags) {
    if (!out) return D_REG_INVARG;
    const char *endp = (flags & D_REG_PEND) ? out->endp : NULL;
    out->magic = 0;
    out->nsub = 0;
    out->host = NULL;

    const int supported = D_REG_EXTENDED | D_REG_ICASE | D_REG_NOSUB |
                          D_REG_NEWLINE | D_REG_NOSPEC | D_REG_PEND;
    if (!pattern || (flags & ~supported)) return D_REG_INVARG;
    if ((flags & D_REG_NOSPEC) && (flags & D_REG_EXTENDED)) return D_REG_INVARG;

    char *owned = NULL;
    const char *pat = pattern;
    size_t pat_len = 0;
    if (flags & D_REG_PEND) {
        if (!endp || endp < pattern) return D_REG_INVARG;
        pat_len = (size_t)(endp - pattern);
        if (memchr(pattern, '\0', pat_len)) return D_REG_INVARG;
        if (!(flags & D_REG_NOSPEC)) {
            owned = malloc(pat_len + 1);
            if (!owned) return D_REG_ESPACE;
            memcpy(owned, pattern, pat_len);
            owned[pat_len] = '\0';
            pat = owned;
        }
    } else if (flags & D_REG_NOSPEC) {
        pat_len = strlen(pattern);
    }

    int hflags = ((flags & D_REG_EXTENDED) ? REG_EXTENDED : 0) |
                 ((flags & D_REG_ICASE)    ? REG_ICASE    : 0) |
                 ((flags & D_REG_NOSUB)    ? REG_NOSUB    : 0) |
                 ((flags & D_REG_NEWLINE)  ? REG_NEWLINE  : 0);
    if (flags & D_REG_NOSPEC) {
        owned = escape_literal_ere(pattern, pat_len);
        if (!owned) return D_REG_ESPACE;
        pat = owned;
        hflags |= REG_EXTENDED;
    }

    struct dx_regex_host *compiled = calloc(1, sizeof *compiled);
    if (!compiled) {
        free(owned);
        return D_REG_ESPACE;
    }
    compiled->nosub = (flags & D_REG_NOSUB) != 0;
    int result = regcomp(&compiled->re, pat, hflags);
    free(owned);
    if (result) {
        free(compiled);
        return darwin_regerror(result);
    }
    out->nsub = compiled->re.re_nsub;
    out->host = compiled;
    out->magic = D_REGEX_MAGIC;
    return 0;
}
DX_FN(regcomp);
static int d_regcomp_l(struct darwin_regex *out, const char *pattern, int flags, locale_t l) {
    locale_t c = l ? 0 : newlocale(LC_ALL_MASK, "C", 0), old = uselocale(l ? l : c);
    int r = d_regcomp(out, pattern, flags);
    uselocale(old);
    if (c) freelocale(c);
    return r;
}
DX_FN(regcomp_l);

static int d_regncomp(struct darwin_regex *out, const char *pattern, size_t len, int flags) {
    if (!out || !pattern) return D_REG_INVARG;
    out->endp = pattern + len;
    return d_regcomp(out, pattern, flags | D_REG_PEND);
}
DX_FN(regncomp);

static int d_regexec(const struct darwin_regex *r, const char *input, size_t count,
                     struct darwin_match *out, int flags) {
    if (!r || r->magic != D_REGEX_MAGIC || !r->host || !input ||
        (flags & ~(D_REG_NOTBOL | D_REG_NOTEOL | D_REG_STARTEND)))
        return D_REG_INVARG;

    int startend = (flags & D_REG_STARTEND) != 0;
    int nosub = r->host->nosub;
    if (startend && (!out || out[0].so < 0 || out[0].eo < out[0].so || out[0].eo > INT_MAX))
        return D_REG_INVARG;
    if (!nosub && count && !out) return D_REG_INVARG;

    size_t want = nosub ? 0 : count;
    size_t alloc_n = want;
    if (startend && alloc_n == 0) alloc_n = 1;
    if (alloc_n > SIZE_MAX / sizeof(regmatch_t)) return D_REG_ESPACE;

    regmatch_t local[16];
    regmatch_t *matches = NULL;
    if (alloc_n > 0) {
        matches = alloc_n <= 16 ? local : malloc(alloc_n * sizeof *matches);
        if (!matches) return D_REG_ESPACE;
        for (size_t i = 0; i < alloc_n; i++) {
            matches[i].rm_so = -1;
            matches[i].rm_eo = -1;
        }
        if (startend) {
            matches[0].rm_so = (regoff_t)out[0].so;
            matches[0].rm_eo = (regoff_t)out[0].eo;
        }
    }

    int host_flags = ((flags & D_REG_NOTBOL)   ? REG_NOTBOL   : 0) |
                     ((flags & D_REG_NOTEOL)   ? REG_NOTEOL   : 0) |
                     ((flags & D_REG_STARTEND) ? REG_STARTEND : 0);
    int result = regexec(&r->host->re, input, want, matches, host_flags);
    if (!result && !nosub) {
        for (size_t i = 0; i < want; i++)
            out[i] = (struct darwin_match){matches[i].rm_so, matches[i].rm_eo};
    }
    if (matches && matches != local) free(matches);
    return darwin_regerror(result);
}
DX_FN(regexec);

static int d_regnexec(const struct darwin_regex *r, const char *input, size_t len,
                      size_t count, struct darwin_match *out, int flags) {
    if (!r || !input || len > (size_t)INT_MAX) return D_REG_INVARG;
    if (count > 0 && out) {
        out[0].so = 0;
        out[0].eo = (int64_t)len;
        return d_regexec(r, input, count, out, flags | D_REG_STARTEND);
    }
    struct darwin_match range = {0, (int64_t)len};
    return d_regexec(r, input, 0, &range, flags | D_REG_STARTEND);
}
DX_FN(regnexec);

static size_t copy_error_string(const char *msg, char *buf, size_t cap) {
    size_t need = strlen(msg) + 1;
    if (buf && cap) {
        size_t n = need < cap ? need : cap;
        memcpy(buf, msg, n - 1);
        buf[n - 1] = '\0';
    }
    return need;
}

static size_t d_regerror(int code, const struct darwin_regex *r, char *buf, size_t cap) {
    static const int native[] = {
        0, REG_NOMATCH, REG_BADPAT, REG_ECOLLATE, REG_ECTYPE, REG_EESCAPE, REG_ESUBREG,
        REG_EBRACK, REG_EPAREN, REG_EBRACE, REG_BADBR, REG_ERANGE, REG_ESPACE, REG_BADRPT,
    };
    const regex_t *host = (r && r->magic == D_REGEX_MAGIC && r->host) ? &r->host->re : NULL;
    if (code >= 0 && (size_t)code < sizeof native / sizeof native[0])
        return regerror(native[code], host, buf, cap);
    const char *msg;
    switch (code) {
    case D_REG_EMPTY:  msg = "Empty (sub)expression"; break;
    case D_REG_ASSERT: msg = "Internal regex assertion failure"; break;
    case D_REG_INVARG: msg = "Invalid argument to regex routine"; break;
    case D_REG_ILLSEQ: msg = "Illegal byte sequence"; break;
    default:           msg = "Unknown regex error"; break;
    }
    return copy_error_string(msg, buf, cap);
}
DX_FN(regerror);

static void d_regfree(struct darwin_regex *r) {
    if (!r || r->magic != D_REGEX_MAGIC || !r->host) return;
    regfree(&r->host->re);
    free(r->host);
    r->host = NULL;
    r->magic = 0;
    r->nsub = 0;
}
DX_FN(regfree);
