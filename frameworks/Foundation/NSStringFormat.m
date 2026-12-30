/* printf-style formatting with %@, for NSString, NSLog and CFString. */
#import "FoundationInternal.h"
#include <ctype.h>

/* ---- formatting ---------------------------------------------------------- */

struct outbuf {
    char *p;
    size_t len, cap;
};
static void out_bytes(struct outbuf *o, const char *s, size_t n) {
    if (o->len + n + 1 > o->cap) {
        o->cap = (o->len + n + 1) * 2;
        o->p = realloc(o->p, o->cap);
    }
    memcpy(o->p + o->len, s, n);
    o->len += n;
    o->p[o->len] = 0;
}
static void out_utf16(struct outbuf *o, const unichar *chars, size_t n) {
    CFStringRef s = CFStringCreateWithBytes(NULL, (const uint8_t *)chars, (CFIndex)n * 2, kCFStringEncodingUTF16LE, 0);
    if (!s) return;
    const char *u = CFStringGetCStringPtr(s, kCFStringEncodingUTF8);
    if (u) out_bytes(o, u, strlen(u));
    CFRelease(s);
}

/* Arguments, read either in order from the va_list or, for formats with
 * positions ("%2$@ %1$@"), all up front: a first pass learns each
 * position's type so the va_list can be walked in order. */
enum { ARG_INT, ARG_LONG, ARG_DOUBLE, ARG_LDOUBLE, ARG_PTR };
union fmt_arg {
    int i;
    long l;
    double d;
    long double ld;
    void *p;
};
struct fmt_args {
    va_list ap;
    union fmt_arg *vals; /* positional mode */
    int count;
};
static union fmt_arg next_arg(struct fmt_args *a, int pos, int kind) {
    union fmt_arg v;
    memset(&v, 0, sizeof v);
    if (a->vals) {
        if (pos >= 1 && pos <= a->count) v = a->vals[pos - 1];
        return v;
    }
    switch (kind) {
    case ARG_INT: v.i = va_arg(a->ap, int); break;
    case ARG_LONG: v.l = va_arg(a->ap, long); break;
    case ARG_DOUBLE: v.d = va_arg(a->ap, double); break;
    case ARG_LDOUBLE: v.ld = va_arg(a->ap, long double); break;
    default: v.p = va_arg(a->ap, void *); break;
    }
    return v;
}

/* One conversion's parts. */
struct fmt_spec {
    int pos;              /* 1-based position, 0 when none */
    char flags[8];
    int width_star, width_pos, prec_star, prec_pos;
    char width[12], prec[12];
    int has_prec;
    int longs, is_size, is_longdouble, shorts;
    char type;
};
static const char *parse_spec(const char *p, struct fmt_spec *sp) {
    memset(sp, 0, sizeof *sp);
    const char *q = p;
    int num = 0;
    while (*q >= '0' && *q <= '9') num = num * 10 + (*q++ - '0');
    if (*q == '$' && q > p) { sp->pos = num; p = q + 1; }
    size_t n = 0;
    while (*p && strchr("-+ #0'", *p)) { if (n < sizeof sp->flags - 1 && *p != '\'') sp->flags[n++] = *p; p++; }
    if (*p == '*') {
        sp->width_star = 1;
        p++;
        const char *ws = p;
        int wn = 0;
        while (*ws >= '0' && *ws <= '9') wn = wn * 10 + (*ws++ - '0');
        if (*ws == '$' && ws > p) { sp->width_pos = wn; p = ws + 1; }
    } else { n = 0; while (*p >= '0' && *p <= '9') { if (n < sizeof sp->width - 1) sp->width[n++] = *p; p++; } }
    if (*p == '.') {
        sp->has_prec = 1;
        p++;
        if (*p == '*') {
            sp->prec_star = 1;
            p++;
            const char *ps = p;
            int pn = 0;
            while (*ps >= '0' && *ps <= '9') pn = pn * 10 + (*ps++ - '0');
            if (*ps == '$' && ps > p) { sp->prec_pos = pn; p = ps + 1; }
        } else { n = 0; while (*p >= '0' && *p <= '9') { if (n < sizeof sp->prec - 1) sp->prec[n++] = *p; p++; } }
    }
    for (;; p++) {
        if (*p == 'l') sp->longs++;
        else if (*p == 'q') sp->longs = 2;
        else if (*p == 'z' || *p == 't' || *p == 'j') sp->is_size = 1;
        else if (*p == 'L') sp->is_longdouble = 1;
        else if (*p == 'h') sp->shorts++;
        else break;
    }
    sp->type = *p;
    return *p ? p + 1 : p;
}
static int spec_kind(const struct fmt_spec *sp) {
    switch (sp->type) {
    case 'd': case 'i': case 'u': case 'o': case 'x': case 'X':
        return sp->longs >= 1 || sp->is_size ? ARG_LONG : ARG_INT;
    case 'c': case 'C': return ARG_INT;
    case 'f': case 'F': case 'e': case 'E': case 'g': case 'G': case 'a': case 'A':
        return sp->is_longdouble ? ARG_LDOUBLE : ARG_DOUBLE;
    default: return ARG_PTR;
    }
}

/* The kinds of the arguments a format takes, by position; -1 for a format
 * that is broken off. */
static int argument_kinds(NSString *format, int kinds[64]) {
    int seq = 0, count = 0;
    for (int i = 0; i < 64; i++) kinds[i] = -1;
    for (const char *p = strchr(format.UTF8String ?: "", '%'); p; p = strchr(p, '%')) {
        if (p[1] == '%') { p += 2; continue; }
        struct fmt_spec sp;
        p = parse_spec(p + 1, &sp);
        if (!sp.type) return -1;
        int at[3], kind[3], n = 0;
        if (sp.width_star) { at[n] = sp.width_pos ? sp.width_pos : ++seq; kind[n++] = ARG_INT; }
        if (sp.prec_star) { at[n] = sp.prec_pos ? sp.prec_pos : ++seq; kind[n++] = ARG_INT; }
        at[n] = sp.pos ? sp.pos : ++seq;
        kind[n++] = sp.type == '@' ? ARG_PTR + 1 : strchr("sSpn", sp.type) ? ARG_PTR + 2 : spec_kind(&sp);
        for (int i = 0; i < n; i++) {
            if (at[i] > 64) return -1;
            kinds[at[i] - 1] = kind[i];
            if (at[i] > count) count = at[i];
        }
    }
    return count;
}
/* Whether `format` takes no argument but those `valid` stands for, each as
 * the same kind of value. */
BOOL BNFormatMatches(NSString *format, NSString *valid) {
    int a[64], b[64], n = argument_kinds(format, a), m = argument_kinds(valid, b);
    if (n < 0 || m < 0 || n > m) return NO;
    for (int i = 0; i < n; i++)
        if (a[i] >= 0 && a[i] != b[i]) return NO;
    return YES;
}

static char *format_utf8(NSString *format, va_list args, const struct BNFormatLocale *loc);
char *BNFormatUTF8(NSString *format, va_list args) { return format_utf8(format, args, NULL); }

/* A locale's separators (an NSLocale; nil formats as C does). */
const struct BNFormatLocale *BNLocaleSeparators(id locale, struct BNFormatLocale *out) {
    if (![locale respondsToSelector:@selector(languageCode)]) return NULL;
    NSString *lang = [locale languageCode], *region = [locale respondsToSelector:@selector(countryCode)] ? [locale countryCode] : nil;
    const char *dec = ".", *group = ",";
    static const char *dot_group[] = {"de", "es", "it", "pt", "nl", "da", "tr", "id", NULL};
    static const char *space_group[] = {"ru", "sv", "nb", "fi", "pl", "cs", "uk", NULL};
    for (int i = 0; dot_group[i]; i++)
        if ([lang isEqualToString:@(dot_group[i])]) { dec = ","; group = [region isEqualToString:@"CH"] ? "\xE2\x80\x99" : "."; }
    for (int i = 0; space_group[i]; i++)
        if ([lang isEqualToString:@(space_group[i])]) { dec = ","; group = "\xC2\xA0"; }
    if ([lang isEqualToString:@"fr"]) { dec = ","; group = [region isEqualToString:@"CA"] ? "\xC2\xA0" : "\xE2\x80\xAF"; }
    snprintf(out->decimal, sizeof out->decimal, "%s", dec);
    snprintf(out->group, sizeof out->group, "%s", group);
    return out;
}

/* A formatted number (C locale: "-1234.5") written with the locale's
 * separators, the integer digits grouped by threes. */
static void out_localized(struct outbuf *o, const char *num, int len, const struct BNFormatLocale *loc, BOOL group) {
    int i = 0;
    while (i < len && !isdigit((unsigned char)num[i])) i++; /* padding, sign */
    out_bytes(o, num, (size_t)i);
    int start = i;
    while (i < len && isdigit((unsigned char)num[i])) i++;
    int digits = i - start;
    for (int k = 0; k < digits; k++) {
        if (group && k > 0 && (digits - k) % 3 == 0) out_bytes(o, loc->group, strlen(loc->group));
        out_bytes(o, num + start + k, 1);
    }
    if (i < len && num[i] == '.') {
        out_bytes(o, loc->decimal, strlen(loc->decimal));
        i++;
    }
    out_bytes(o, num + i, (size_t)(len - i));
}

static char *format_utf8(NSString *format, va_list args, const struct BNFormatLocale *loc) {
    struct outbuf o = {malloc(64), 0, 64};
    o.p[0] = 0;
    const char *f = format ? format.UTF8String : "";
    if (!f) f = "";
    struct fmt_args a;
    va_copy(a.ap, args);
    a.vals = NULL;
    a.count = 0;
    /* positional formats: learn the types, then read every argument */
    if (strchr(f, '$')) {
        int kinds[64], maxpos = 0;
        for (int i = 0; i < 64; i++) kinds[i] = ARG_INT;
        for (const char *p = strchr(f, '%'); p; p = strchr(p, '%')) {
            if (p[1] == '%') { p += 2; continue; }
            struct fmt_spec sp;
            p = parse_spec(p + 1, &sp);
            if (sp.width_pos >= 1 && sp.width_pos <= 64) {
                kinds[sp.width_pos - 1] = ARG_INT;
                if (sp.width_pos > maxpos) maxpos = sp.width_pos;
            }
            if (sp.prec_pos >= 1 && sp.prec_pos <= 64) {
                kinds[sp.prec_pos - 1] = ARG_INT;
                if (sp.prec_pos > maxpos) maxpos = sp.prec_pos;
            }
            if (sp.pos >= 1 && sp.pos <= 64 && sp.type && sp.type != '%') {
                kinds[sp.pos - 1] = spec_kind(&sp);
                if (sp.pos > maxpos) maxpos = sp.pos;
            }
        }
        if (maxpos) {
            a.vals = calloc((size_t)maxpos, sizeof *a.vals);
            for (int i = 0; i < maxpos; i++) {
                switch (kinds[i]) {
                case ARG_INT: a.vals[i].i = va_arg(a.ap, int); break;
                case ARG_LONG: a.vals[i].l = va_arg(a.ap, long); break;
                case ARG_DOUBLE: a.vals[i].d = va_arg(a.ap, double); break;
                case ARG_LDOUBLE: a.vals[i].ld = va_arg(a.ap, long double); break;
                default: a.vals[i].p = va_arg(a.ap, void *); break;
                }
            }
            a.count = maxpos;
        }
    }
    int seq = 0; /* the next position for conversions without one */
    while (*f) {
        const char *pct = strchr(f, '%');
        if (!pct) {
            out_bytes(&o, f, strlen(f));
            break;
        }
        out_bytes(&o, f, (size_t)(pct - f));
        struct fmt_spec sp;
        const char *after = parse_spec(pct + 1, &sp);
        char type = sp.type;
        if (!type) break;
        f = after;
        if (type == '%') {
            out_bytes(&o, "%", 1);
            continue;
        }
        /* rebuild a printf spec without the position */
        char spec[64];
        size_t n = 0;
        spec[n++] = '%';
        n += (size_t)snprintf(spec + n, sizeof spec - n, "%s", sp.flags);
        if (sp.width_star) {
            int w = next_arg(&a, sp.width_pos ? sp.width_pos : ++seq, ARG_INT).i;
            n += (size_t)snprintf(spec + n, sizeof spec - n, "%d", w);
        } else {
            n += (size_t)snprintf(spec + n, sizeof spec - n, "%s", sp.width);
        }
        if (sp.has_prec) {
            if (sp.prec_star) {
                int pr = next_arg(&a, sp.prec_pos ? sp.prec_pos : ++seq, ARG_INT).i;
                n += (size_t)snprintf(spec + n, sizeof spec - n, ".%d", pr < 0 ? 0 : pr);
            } else {
                n += (size_t)snprintf(spec + n, sizeof spec - n, ".%s", sp.prec);
            }
        }
        int pos = sp.pos ? sp.pos : ++seq;
        int kind = spec_kind(&sp);
        char tmp[512];
        switch (type) {
        case '@': {
            id obj = (__bridge id)next_arg(&a, pos, ARG_PTR).p;
            NSString *d = BNDescribe(obj);
            const char *u = d.UTF8String;
            if (u) out_bytes(&o, u, strlen(u));
            break;
        }
        case 'd': case 'i': case 'u': case 'o': case 'x': case 'X': case 'c': {
            int len;
            union fmt_arg v = next_arg(&a, pos, kind);
            if (type == 'c') {
                snprintf(spec + n, sizeof spec - n, "c");
                len = snprintf(tmp, sizeof tmp, spec, v.i);
            } else if (kind == ARG_LONG) {
                snprintf(spec + n, sizeof spec - n, "ll%c", type);
                len = snprintf(tmp, sizeof tmp, spec, (long long)v.l);
            } else {
                snprintf(spec + n, sizeof spec - n, "%s%c", sp.shorts == 2 ? "hh" : sp.shorts == 1 ? "h" : "", type);
                len = snprintf(tmp, sizeof tmp, spec, v.i);
            }
            if (len > (int)sizeof tmp - 1) len = (int)sizeof tmp - 1;
            if (len > 0 && loc && (type == 'd' || type == 'i' || type == 'u')) out_localized(&o, tmp, len, loc, YES);
            else if (len > 0) out_bytes(&o, tmp, (size_t)len);
            break;
        }
        case 'f': case 'F': case 'e': case 'E': case 'g': case 'G': case 'a': case 'A': {
            int len;
            union fmt_arg v = next_arg(&a, pos, kind);
            char *buf = tmp;
            if (kind == ARG_LDOUBLE) {
                snprintf(spec + n, sizeof spec - n, "L%c", type);
                len = snprintf(tmp, sizeof tmp, spec, v.ld);
                if (len >= (int)sizeof tmp) {
                    buf = malloc((size_t)len + 1);
                    if (buf) snprintf(buf, (size_t)len + 1, spec, v.ld);
                    else { buf = tmp; len = (int)sizeof tmp - 1; }
                }
            } else {
                snprintf(spec + n, sizeof spec - n, "%c", type);
                len = snprintf(tmp, sizeof tmp, spec, v.d);
                if (len >= (int)sizeof tmp) {
                    buf = malloc((size_t)len + 1);
                    if (buf) snprintf(buf, (size_t)len + 1, spec, v.d);
                    else { buf = tmp; len = (int)sizeof tmp - 1; }
                }
            }
            /* with a locale: its separators; fixed notation is grouped */
            if (len > 0 && loc && isdigit((unsigned char)buf[len - 1]))
                out_localized(&o, buf, len, loc, type == 'f' || type == 'F');
            else if (len > 0) out_bytes(&o, buf, (size_t)len);
            if (buf != tmp) free(buf);
            break;
        }
        case 's': {
            const char *s = next_arg(&a, pos, ARG_PTR).p;
            if (!s) s = "(null)";
            snprintf(spec + n, sizeof spec - n, "s");
            int len = snprintf(NULL, 0, spec, s);
            if (len > 0) {
                char *big = malloc((size_t)len + 1);
                snprintf(big, (size_t)len + 1, spec, s);
                out_bytes(&o, big, (size_t)len);
                free(big);
            }
            break;
        }
        case 'p': {
            /* as on macOS: null is 0x0, not glibc's "(nil)" */
            int len = snprintf(tmp, sizeof tmp, "0x%lx", (unsigned long)(uintptr_t)next_arg(&a, pos, ARG_PTR).p);
            out_bytes(&o, tmp, (size_t)len);
            break;
        }
        case 'C': {
            unichar c = (unichar)next_arg(&a, pos, ARG_INT).i;
            out_utf16(&o, &c, 1);
            break;
        }
        case 'S': {
            const unichar *s = next_arg(&a, pos, ARG_PTR).p;
            size_t len = 0;
            while (s && s[len]) len++;
            if (s) out_utf16(&o, s, len);
            break;
        }
        default:
            out_bytes(&o, pct, (size_t)(f - pct));
            break;
        }
    }
    va_end(a.ap);
    free(a.vals);
    return o.p;
}

NSString *BNFormatStringLocale(NSString *format, va_list args, BOOL mutable, const struct BNFormatLocale *loc) {
    char *utf8 = format_utf8(format, args, loc);
    CFStringRef s = CFStringCreateWithCString(NULL, utf8, kCFStringEncodingUTF8);
    /* A %s given something not UTF-8 (or not a C string at all): keep the
     * text, the bad bytes as U+FFFD, rather than nothing. */
    if (!s) {
        size_t n = strlen(utf8);
        char *fixed = malloc(n * 3 + 1), *w = fixed;
        const unsigned char *r = (const unsigned char *)utf8, *end = r + n;
        while (r < end) {
            unsigned c = *r;
            int len = c < 0x80 ? 1 : (c >> 5) == 6 ? 2 : (c >> 4) == 14 ? 3 : (c >> 3) == 30 ? 4 : 0;
            int ok = len > 0 && r + len <= end;
            for (int k = 1; ok && k < len; k++) ok = (r[k] & 0xC0) == 0x80;
            if (ok && len == 2) ok = c >= 0xC2;
            if (ok) {
                memcpy(w, r, (size_t)len);
                w += len;
                r += len;
            } else {
                memcpy(w, "\xEF\xBF\xBD", 3);
                w += 3;
                r++;
            }
        }
        *w = 0;
        s = CFStringCreateWithCString(NULL, fixed, kCFStringEncodingUTF8);
        free(fixed);
    }
    free(utf8);
    if (mutable && s) {
        CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, s);
        CFRelease(s);
        return (__bridge_transfer NSMutableString *)m;
    }
    return (__bridge_transfer NSString *)s;
}

NSString *BNFormatString(NSString *format, va_list args, BOOL mutable) {
    return BNFormatStringLocale(format, args, mutable, NULL);
}

void NSLogv(NSString *format, va_list args) {
    char *utf8 = BNFormatUTF8(format, args);
    struct timespec ts;
    struct tm tm;
    char stamp[40];
    clock_gettime(CLOCK_REALTIME, &ts);
    localtime_r(&ts.tv_sec, &tm);
    strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M:%S", &tm);
    size_t len = strlen(utf8);
    dprintf(2, "%s.%03ld %s[%d] %s%s", stamp, ts.tv_nsec / 1000000, getprogname(), getpid(), utf8,
            len && utf8[len - 1] == '\n' ? "" : "\n");
    free(utf8);
}
/* The level is syslog's; the log here has one. */
void CFLog(CFOptionFlags level, CFStringRef format, ...) {
    va_list args;
    va_start(args, format);
    NSLogv((__bridge NSString *)format, args);
    va_end(args);
}
void NSLog(NSString *format, ...) {
    va_list ap;
    va_start(ap, format);
    NSLogv(format, ap);
    va_end(ap);
}

/* ---- CFString's formatting, which is NSString's (see format.c) ---------------- */

CFStringRef bitten_CFStringFormat(CFStringRef format, va_list args) {
    return (__bridge_retained CFStringRef)BNFormatString((__bridge NSString *)format, args, NO);
}
