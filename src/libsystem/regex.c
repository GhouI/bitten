/* POSIX regex bridge. Darwin's regex_t stores an opaque pointer and its
 * regmatch_t uses 64-bit offsets; glibc's layouts and flags are different. */
#define _GNU_SOURCE
#include <limits.h>
#include <regex.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include "dx.h"

struct darwin_regex {
    int magic;
    size_t nsub;
    const char *endp;
    regex_t *host;
};
struct darwin_match { int64_t so, eo; };

enum { D_REGEX_MAGIC = 0x44525831, D_INVARG = 16, D_ESPACE = 12 };
static int darwin_regerror(int e) {
    switch (e) {
        case 0: return 0;
        case REG_NOMATCH: return 1;
        case REG_BADPAT: return 2;
        case REG_ECOLLATE: return 3;
        case REG_ECTYPE: return 4;
        case REG_EESCAPE: return 5;
        case REG_ESUBREG: return 6;
        case REG_EBRACK: return 7;
        case REG_EPAREN: return 8;
        case REG_EBRACE: return 9;
        case REG_BADBR: return 10;
        case REG_ERANGE: return 11;
        case REG_ESPACE: return D_ESPACE;
        case REG_BADRPT: return 13;
        default: return 2;
    }
}

static int d_regcomp(struct darwin_regex *out, const char *pattern, int flags) {
    if (!out) return D_INVARG;
    out->magic = 0;
    out->nsub = 0;
    out->host = NULL;
    if (!pattern || (flags & ~017)) return D_INVARG; /* POSIX mode only */
    int hflags = (flags & 1 ? REG_EXTENDED : 0) | (flags & 2 ? REG_ICASE : 0) |
                 (flags & 4 ? REG_NOSUB : 0) | (flags & 8 ? REG_NEWLINE : 0);
    regex_t *compiled = calloc(1, sizeof *compiled);
    if (!compiled) return D_ESPACE;
    int result = regcomp(compiled, pattern, hflags);
    if (result) { free(compiled); return darwin_regerror(result); }
    out->nsub = compiled->re_nsub;
    out->host = compiled;
    out->magic = D_REGEX_MAGIC;
    return 0;
}
DX_FN(regcomp);

static int d_regexec(const struct darwin_regex *r, const char *input, size_t count,
                     struct darwin_match *out, int flags) {
    if (!r || r->magic != D_REGEX_MAGIC || !r->host || !input || (flags & ~7))
        return D_INVARG;
    if ((count && !out) || ((flags & 4) && (!out || out[0].so < 0 || out[0].eo < out[0].so ||
                                            out[0].eo > INT_MAX))) return D_INVARG;
    size_t n = count;
    if (!n && (flags & 4)) n = 1;
    if (n > SIZE_MAX / sizeof(regmatch_t)) return D_ESPACE;
    regmatch_t local[16];
    regmatch_t *matches = n <= 16 ? local : malloc(n * sizeof *matches);
    if (!matches) return D_ESPACE;
    int host_flags = (flags & 1 ? REG_NOTBOL : 0) | (flags & 2 ? REG_NOTEOL : 0) |
                     (flags & 4 ? REG_STARTEND : 0);
    if (flags & 4) {
        matches[0].rm_so = (regoff_t)out[0].so;
        matches[0].rm_eo = (regoff_t)out[0].eo;
    }
    int result = regexec(r->host, input, count, matches, host_flags);
    if (!result && !r->host->no_sub)
        for (size_t i = 0; i < count; i++)
            out[i] = (struct darwin_match){matches[i].rm_so, matches[i].rm_eo};
    if (matches != local) free(matches);
    return darwin_regerror(result);
}
DX_FN(regexec);

static size_t d_regerror(int code, const struct darwin_regex *r, char *buf, size_t cap) {
    static const int native[] = {
        0, REG_NOMATCH, REG_BADPAT, REG_ECOLLATE, REG_ECTYPE, REG_EESCAPE, REG_ESUBREG,
        REG_EBRACK, REG_EPAREN, REG_EBRACE, REG_BADBR, REG_ERANGE, REG_ESPACE, REG_BADRPT,
    };
    if (code >= 0 && (size_t)code < sizeof native / sizeof native[0])
        return regerror(native[code], r && r->magic == D_REGEX_MAGIC ? r->host : NULL, buf, cap);
    const char *msg = code == D_INVARG ? "Invalid argument to regex routine" : "Unknown regex error";
    size_t need = strlen(msg) + 1;
    if (buf && cap) {
        size_t n = need < cap ? need : cap;
        memcpy(buf, msg, n - 1);
        buf[n - 1] = '\0';
    }
    return need;
}
DX_FN(regerror);

static void d_regfree(struct darwin_regex *r) {
    if (!r || r->magic != D_REGEX_MAGIC || !r->host) return;
    regfree(r->host);
    free(r->host);
    r->host = NULL;
    r->magic = 0;
    r->nsub = 0;
}
DX_FN(regfree);
