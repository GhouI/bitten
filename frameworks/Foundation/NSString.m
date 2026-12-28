#import "FoundationInternal.h"
#include <ctype.h>

CFStringEncoding BNCFEncoding(NSStringEncoding encoding) {
    switch (encoding) {
    case NSASCIIStringEncoding: return kCFStringEncodingASCII;
    case NSUTF8StringEncoding: return kCFStringEncodingUTF8;
    case NSISOLatin1StringEncoding: return kCFStringEncodingISOLatin1;
    case NSMacOSRomanStringEncoding: return kCFStringEncodingMacRoman;
    case NSUTF16StringEncoding: return kCFStringEncodingUTF16;
    case NSUTF16LittleEndianStringEncoding: return kCFStringEncodingUTF16LE;
    case NSUTF16BigEndianStringEncoding: return kCFStringEncodingUTF16BE;
    }
    return kCFStringEncodingUTF8;
}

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

/* How a locale writes numbers in a format: its decimal and grouping
 * separators (UTF-8). */
struct fmt_locale {
    char decimal[8], group[8];
};
static char *format_utf8(NSString *format, va_list args, const struct fmt_locale *loc);
char *BNFormatUTF8(NSString *format, va_list args) { return format_utf8(format, args, NULL); }

/* A locale's separators (an NSLocale; nil formats as C does). */
static const struct fmt_locale *locale_separators(id locale, struct fmt_locale *out) {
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
static void out_localized(struct outbuf *o, const char *num, int len, const struct fmt_locale *loc, BOOL group) {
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

static char *format_utf8(NSString *format, va_list args, const struct fmt_locale *loc) {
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

static NSString *format_string_locale(NSString *format, va_list args, BOOL mutable, const struct fmt_locale *loc);
static NSString *format_string(NSString *format, va_list args, BOOL mutable) {
    return format_string_locale(format, args, mutable, NULL);
}
static NSString *format_string_locale(NSString *format, va_list args, BOOL mutable, const struct fmt_locale *loc) {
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
void NSLog(NSString *format, ...) {
    va_list ap;
    va_start(ap, format);
    NSLogv(format, ap);
    va_end(ap);
}

/* ---- NSString ------------------------------------------------------------- */

static BOOL wants_mutable(id self) { return [self isKindOfClass:[NSMutableString class]]; }

/* Wrap a +1 CFString as the result of an initialiser on `self`. */
static id adopt(id self, CFStringRef s) {
    if (!s) return nil;
    if (wants_mutable(self)) {
        CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, s);
        CFRelease(s);
        return (__bridge_transfer id)m;
    }
    return (__bridge_transfer id)s;
}

static void check_index(NSString *s, NSUInteger index, const char *what) {
    if (index > s.length) BNRaise("NSRangeException", "-[NSString %s]: index %lu out of bounds; string length %lu", what, index, s.length);
}
static void check_range(NSString *s, NSRange range, const char *what) {
    NSUInteger len = s.length;
    if (range.location > len || range.length > len - range.location)
        BNRaise("NSRangeException", "-[NSString %s]: range {%lu, %lu} out of bounds; string length %lu", what,
                (unsigned long)range.location, (unsigned long)range.length, (unsigned long)len);
}

@implementation NSString (Foundation)
+ (instancetype)string { return [[self alloc] init]; }
+ (instancetype)stringWithUTF8String:(const char *)c { return [[self alloc] initWithUTF8String:c]; }
+ (instancetype)stringWithCString:(const char *)c encoding:(NSStringEncoding)e { return [[self alloc] initWithCString:c encoding:e]; }
+ (instancetype)stringWithString:(NSString *)s { return [[self alloc] initWithString:s]; }
+ (instancetype)stringWithFormat:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *s = format_string(format, ap, [self isSubclassOfClass:[NSMutableString class]]);
    va_end(ap);
    return s;
}

/* The C string methods from before encodings were named: they use the
 * system's encoding, which is Mac Roman wherever the language is written in
 * Latin letters. */
+ (NSStringEncoding)defaultCStringEncoding { return NSMacOSRomanStringEncoding; }
+ (instancetype)stringWithCString:(const char *)c { return [[self alloc] initWithCString:c]; }
+ (instancetype)stringWithCString:(const char *)c length:(NSUInteger)n { return [[self alloc] initWithCString:c length:n]; }
- (instancetype)initWithCString:(const char *)c { return [self initWithCString:c encoding:[NSString defaultCStringEncoding]]; }
- (instancetype)initWithCString:(const char *)c length:(NSUInteger)n {
    return [self initWithBytes:c length:n encoding:[NSString defaultCStringEncoding]];
}
- (instancetype)initWithCStringNoCopy:(char *)c length:(NSUInteger)n freeWhenDone:(BOOL)done {
    self = [self initWithCString:c length:n];
    if (done) free(c);
    return self;
}
- (const char *)cString {
    const char *c = [self cStringUsingEncoding:[NSString defaultCStringEncoding]];
    if (!c) BNRaise("NSCharacterConversionException", "-[NSString cString]: a character has no form in the C string encoding");
    return c;
}
- (const char *)lossyCString {
    __autoreleasing NSMutableData *d = [[self dataUsingEncoding:[NSString defaultCStringEncoding] allowLossyConversion:YES] mutableCopy];
    [d appendBytes:"" length:1];
    return d.bytes; /* lives until the pool drains */
}
- (NSUInteger)cStringLength { return [self lengthOfBytesUsingEncoding:[NSString defaultCStringEncoding]]; }
- (void)getCString:(char *)buffer { [self getCString:buffer maxLength:NSUIntegerMax]; }
- (void)getCString:(char *)buffer maxLength:(NSUInteger)max {
    [self getCString:buffer maxLength:max == NSUIntegerMax ? self.cStringLength + 1 : max + 1 encoding:[NSString defaultCStringEncoding]];
}

- (instancetype)init { return adopt(self, CFStringCreateWithCString(NULL, "", kCFStringEncodingUTF8)); }
- (instancetype)initWithUTF8String:(const char *)c {
    if (!c) BNRaise("NSInvalidArgumentException", "-[NSString initWithUTF8String:]: NULL cString");
    return adopt(self, CFStringCreateWithCString(NULL, c, kCFStringEncodingUTF8));
}
- (instancetype)initWithCString:(const char *)c encoding:(NSStringEncoding)e {
    return c ? adopt(self, CFStringCreateWithCString(NULL, c, BNCFEncoding(e))) : nil;
}
- (instancetype)initWithBytes:(const void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)e {
    return adopt(self, CFStringCreateWithBytes(NULL, bytes, (CFIndex)length, BNCFEncoding(e), e == NSUTF16StringEncoding));
}
- (instancetype)initWithData:(NSData *)data encoding:(NSStringEncoding)e {
    CFDataRef d = (__bridge CFDataRef)data;
    return adopt(self, CFStringCreateWithBytes(NULL, CFDataGetBytePtr(d), CFDataGetLength(d), BNCFEncoding(e), e == NSUTF16StringEncoding));
}
+ (instancetype)stringWithCharacters:(const unichar *)chars length:(NSUInteger)length {
    return [[self alloc] initWithCharacters:chars length:length];
}
- (instancetype)initWithCharacters:(const unichar *)chars length:(NSUInteger)length {
    return adopt(self, CFStringCreateWithBytes(NULL, (const uint8_t *)chars, (CFIndex)length * 2, kCFStringEncodingUTF16LE, 0));
}
- (instancetype)initWithString:(NSString *)s {
    if (!s) BNRaise("NSInvalidArgumentException", "-[NSString initWithString:]: nil argument");
    return adopt(self, CFStringCreateCopy(NULL, CFS(s)));
}
- (instancetype)initWithFormat:(NSString *)format arguments:(va_list)args {
    return format_string(format, args, wants_mutable(self));
}
/* With a locale, numbers take its separators: decimal integers and
 * fixed-notation floats are grouped ("1,234"), as macOS does. */
- (instancetype)initWithFormat:(NSString *)format locale:(id)locale arguments:(va_list)args {
    struct fmt_locale sep;
    return format_string_locale(format, args, wants_mutable(self), locale_separators(locale, &sep));
}
- (instancetype)initWithFormat:(NSString *)format locale:(id)locale, ... {
    struct fmt_locale sep;
    va_list ap;
    va_start(ap, locale);
    NSString *s = format_string_locale(format, ap, wants_mutable(self), locale_separators(locale, &sep));
    va_end(ap);
    return s;
}
+ (instancetype)localizedStringWithFormat:(NSString *)format, ... {
    struct fmt_locale sep;
    va_list ap;
    va_start(ap, format);
    NSString *s = format_string_locale(format, ap, [self isSubclassOfClass:[NSMutableString class]], locale_separators([NSLocale currentLocale], &sep));
    va_end(ap);
    return s;
}
- (instancetype)initWithFormat:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *s = format_string(format, ap, wants_mutable(self));
    va_end(ap);
    return s;
}

- (NSUInteger)length { return (NSUInteger)CFStringGetLength(CFS(self)); }
- (unichar)characterAtIndex:(NSUInteger)index {
    if (index >= self.length) BNRaise("NSRangeException", "-[NSString characterAtIndex:]: index %lu out of bounds; string length %lu", index, self.length);
    return CFStringGetCharacterAtIndex(CFS(self), (CFIndex)index);
}
- (void)getCharacters:(unichar *)buffer { [self getCharacters:buffer range:NSMakeRange(0, self.length)]; }
- (void)getCharacters:(unichar *)buffer range:(NSRange)range {
    check_range(self, range, "getCharacters:range:");
    CFStringGetCharacters(CFS(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length), buffer);
}
- (const char *)UTF8String { return [self cStringUsingEncoding:NSUTF8StringEncoding]; }
- (const char *)cStringUsingEncoding:(NSStringEncoding)e {
    const char *direct = CFStringGetCStringPtr(CFS(self), BNCFEncoding(e));
    if (direct) return direct;
    /* converted bytes live as long as an autoreleased data object */
    NSData *data = [self dataUsingEncoding:e];
    if (!data) return NULL;
    CFMutableDataRef m = CFDataCreateMutableCopy(NULL, 0, (__bridge CFDataRef)data);
    CFDataAppendBytes(m, (const uint8_t *)"\0\0", 2);
    __autoreleasing NSData *keep = (__bridge_transfer NSData *)m; /* lives until the pool drains */
    return (const char *)CFDataGetBytePtr((__bridge CFDataRef)keep);
}
- (BOOL)getCString:(char *)buffer maxLength:(NSUInteger)maxBufferCount encoding:(NSStringEncoding)e {
    if (!buffer || maxBufferCount == 0) return NO;
    CFIndex cap = maxBufferCount > (NSUInteger)__LONG_MAX__ ? (CFIndex)__LONG_MAX__ : (CFIndex)maxBufferCount;
    return CFStringGetCString(CFS(self), buffer, cap, BNCFEncoding(e));
}
- (NSUInteger)lengthOfBytesUsingEncoding:(NSStringEncoding)e {
    NSData *d = [self dataUsingEncoding:e];
    return d ? (NSUInteger)CFDataGetLength((__bridge CFDataRef)d) : 0;
}
- (NSData *)dataUsingEncoding:(NSStringEncoding)e {
    return (__bridge_transfer NSData *)CFStringCreateExternalRepresentation(NULL, CFS(self), BNCFEncoding(e), 0);
}
- (NSData *)dataUsingEncoding:(NSStringEncoding)e allowLossyConversion:(BOOL)lossy {
    return (__bridge_transfer NSData *)CFStringCreateExternalRepresentation(NULL, CFS(self), BNCFEncoding(e), lossy ? '?' : 0);
}
- (BOOL)canBeConvertedToEncoding:(NSStringEncoding)e { return [self dataUsingEncoding:e] != nil; }

- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFStringCreateCopy(NULL, CFS(self)); }
- (id)mutableCopyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFStringCreateMutableCopy(NULL, 0, CFS(self)); }
- (NSString *)description { return self; }

- (BOOL)isEqualToString:(NSString *)other { return other && CFEqual(CFS(self), CFS(other)); }
- (NSComparisonResult)compare:(NSString *)other { return [self compare:other options:0]; }
- (NSComparisonResult)compare:(NSString *)other options:(NSStringCompareOptions)mask {
    if (!other) return NSOrderedDescending;
    return (NSComparisonResult)CFStringCompare(CFS(self), CFS(other), (mask & NSCaseInsensitiveSearch) ? kCFCompareCaseInsensitive : 0);
}
- (NSComparisonResult)caseInsensitiveCompare:(NSString *)other { return [self compare:other options:NSCaseInsensitiveSearch]; }
/* As a person expects words sorted: letters whatever their case, then
 * lowercase first between equals. (Accented letters sort by code point.) */
- (NSComparisonResult)localizedCompare:(NSString *)other {
    NSComparisonResult r = [self caseInsensitiveCompare:other];
    return r != NSOrderedSame ? r : (NSComparisonResult)-[self compare:other];
}
- (NSComparisonResult)localizedCaseInsensitiveCompare:(NSString *)other { return [self caseInsensitiveCompare:other]; }
/* The Finder's order: runs of digits compare as numbers. */
- (NSComparisonResult)localizedStandardCompare:(NSString *)other {
    if (!other) return NSOrderedDescending;
    CFOptionFlags flags = kCFCompareCaseInsensitive | kCFCompareNumerically | kCFCompareNonliteral;
    NSComparisonResult r = (NSComparisonResult)CFStringCompare(CFS(self), CFS(other), flags);
    return r != NSOrderedSame ? r : [self localizedCompare:other];
}
- (BOOL)localizedCaseInsensitiveContainsString:(NSString *)s {
    return [self rangeOfString:s options:NSCaseInsensitiveSearch].location != NSNotFound;
}
- (NSString *)stringByAbbreviatingWithTildeInPath {
    NSString *home = NSHomeDirectory();
    if ([self isEqualToString:home]) return @"~";
    if (home.length > 1 && [self hasPrefix:[home stringByAppendingString:@"/"]])
        return [@"~" stringByAppendingString:[self substringFromIndex:home.length]];
    return self;
}
- (BOOL)hasPrefix:(NSString *)p { return p && CFStringHasPrefix(CFS(self), CFS(p)); }
- (BOOL)hasSuffix:(NSString *)s { return s && CFStringHasSuffix(CFS(self), CFS(s)); }

/* Where pin[0..m) first (or, backwards, last) occurs in hay within
 * [from, to); anchored, only at the start (or end) of that range. Case
 * folding, if asked, is already done. */
static NSRange find_chars(const unichar *hay, NSUInteger from, NSUInteger to, const unichar *pin, NSUInteger m,
                          NSStringCompareOptions mask) {
    NSRange none = {NSNotFound, 0};
    if (m == 0 || to < from || to - from < m) return none;
    size_t bytes = m * sizeof(unichar);
    if (mask & NSBackwardsSearch) {
        NSUInteger last = to - m;
        for (NSUInteger i = last + 1; i-- > from;) {
            if (hay[i] == pin[0] && !memcmp(hay + i, pin, bytes)) return NSMakeRange(i, m);
            if (mask & NSAnchoredSearch) break;
        }
    } else {
        for (NSUInteger i = from; i + m <= to; i++) {
            if (hay[i] == pin[0] && !memcmp(hay + i, pin, bytes)) return NSMakeRange(i, m);
            if (mask & NSAnchoredSearch) break;
        }
    }
    return none;
}
static void fold_ascii(unichar *c, NSUInteger n) {
    for (NSUInteger i = 0; i < n; i++) if (c[i] >= 'A' && c[i] <= 'Z') c[i] += 32;
}
- (NSRange)rangeOfString:(NSString *)needle options:(NSStringCompareOptions)mask {
    return [self rangeOfString:needle options:mask range:NSMakeRange(0, self.length)];
}
- (NSRange)rangeOfString:(NSString *)needle options:(NSStringCompareOptions)mask range:(NSRange)range {
    check_range(self, range, "rangeOfString:options:range:");
    NSUInteger m = needle.length;
    NSRange none = {NSNotFound, 0};
    if (!needle || m == 0 || m > range.length) return none;
    unichar hstack[256], pstack[64];
    unichar *hay = range.length <= 256 ? hstack : malloc(range.length * sizeof(unichar));
    unichar *pin = m <= 64 ? pstack : malloc(m * sizeof(unichar));
    [self getCharacters:hay range:range];
    [needle getCharacters:pin range:NSMakeRange(0, m)];
    if (mask & NSCaseInsensitiveSearch) {
        fold_ascii(hay, range.length);
        fold_ascii(pin, m);
    }
    NSRange found = find_chars(hay, 0, range.length, pin, m, mask);
    if (found.location != NSNotFound) found.location += range.location;
    if (hay != hstack) free(hay);
    if (pin != pstack) free(pin);
    return found;
}
- (NSRange)rangeOfString:(NSString *)needle { return [self rangeOfString:needle options:0]; }
/* The composed character (surrogate pair, base plus combining marks) at i. */
- (NSRange)rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)i {
    NSUInteger n = self.length;
    check_index(self, i + 1, "rangeOfComposedCharacterSequenceAtIndex:");
    NSUInteger start = i, end = i + 1;
    unichar c = [self characterAtIndex:i];
    if (c >= 0xDC00 && c <= 0xDFFF && i > 0) start--;
    else if (c >= 0xD800 && c <= 0xDBFF && end < n) end++;
    while (end < n) {
        unichar d = [self characterAtIndex:end];
        if (!((d >= 0x300 && d <= 0x36F) || (d >= 0xFE00 && d <= 0xFE0F) || d == 0x200D || (d >= 0x20D0 && d <= 0x20FF)))
            break;
        end++;
        if (d == 0x200D && end < n) end++;
    }
    return NSMakeRange(start, end - start);
}
- (NSRange)rangeOfComposedCharacterSequencesForRange:(NSRange)r {
    if (!r.length) return [self rangeOfComposedCharacterSequenceAtIndex:r.location];
    NSRange a = [self rangeOfComposedCharacterSequenceAtIndex:r.location];
    NSRange b = [self rangeOfComposedCharacterSequenceAtIndex:NSMaxRange(r) - 1];
    return NSUnionRange(a, b);
}
/* The line (or paragraph: the same for \n, \r, \r\n, U+2028/9) containing range. */
- (void)getLineStart:(NSUInteger *)startp end:(NSUInteger *)endp contentsEnd:(NSUInteger *)contentsEndp
            forRange:(NSRange)range {
    NSUInteger n = self.length, start = MIN(range.location, n), end = MIN(NSMaxRange(range), n);
    while (start > 0) {
        unichar c = [self characterAtIndex:start - 1];
        if (c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029) break;
        start--;
    }
    if (range.length && end > 0) end--;
    while (end < n) {
        unichar c = [self characterAtIndex:end];
        if (c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029) break;
        end++;
    }
    NSUInteger contents = end;
    if (end < n) {
        end++;
        if ([self characterAtIndex:end - 1] == '\r' && end < n && [self characterAtIndex:end] == '\n') end++;
    }
    if (startp) *startp = start;
    if (endp) *endp = end;
    if (contentsEndp) *contentsEndp = contents;
}
- (void)getParagraphStart:(NSUInteger *)s end:(NSUInteger *)e contentsEnd:(NSUInteger *)c forRange:(NSRange)r {
    [self getLineStart:s end:e contentsEnd:c forRange:r];
}
- (NSRange)lineRangeForRange:(NSRange)r {
    NSUInteger s, e;
    [self getLineStart:&s end:&e contentsEnd:NULL forRange:r];
    return NSMakeRange(s, e - s);
}
- (NSRange)paragraphRangeForRange:(NSRange)r { return [self lineRangeForRange:r]; }
static BOOL is_word_char(unichar c) {
    return (c >= '0' && c <= '9') || (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || c == '\'' || c == '_' ||
           (c >= 0xc0 && c != 0xd7 && c != 0xf7 && !(c >= 0x2000 && c <= 0x206f) && c != 0x3000);
}
static BOOL is_sentence_end(unichar c) { return c == '.' || c == '!' || c == '?'; }
static BOOL is_blank(unichar c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0xa0; }
- (void)enumerateSubstringsInRange:(NSRange)range options:(NSStringEnumerationOptions)opts
                        usingBlock:(void (^)(NSString *, NSRange, NSRange, BOOL *))block {
    check_range(self, range, "enumerateSubstringsInRange:options:usingBlock:");
    NSUInteger kind = opts & 0xff, end = NSMaxRange(range), i = range.location, count = 0, cap = 16;
    NSRange (*pieces)[2] = malloc(cap * sizeof *pieces);
    while (i < end) {
        NSRange sub, enclosing;
        if (kind == NSStringEnumerationByComposedCharacterSequences) {
            sub = enclosing = NSIntersectionRange([self rangeOfComposedCharacterSequenceAtIndex:i], range);
        } else if (kind == NSStringEnumerationByWords) {
            NSUInteger start = i;
            while (i < end && !is_word_char([self characterAtIndex:i])) i++;
            if (i == end) break;
            NSUInteger w = i;
            while (i < end && is_word_char([self characterAtIndex:i])) i++;
            NSUInteger e = i;
            while (e < end && !is_word_char([self characterAtIndex:e])) e++;
            sub = NSMakeRange(w, i - w);
            enclosing = NSMakeRange(start, e - start);
        } else if (kind == NSStringEnumerationBySentences) {
            NSUInteger s = i;
            while (s < end && is_blank([self characterAtIndex:s])) s++;
            if (s == end) break;
            NSUInteger e = s;
            while (e < end) {
                unichar c = [self characterAtIndex:e];
                if (c == '\n' || c == 0x2029) break;
                e++;
                if (is_sentence_end(c)) {
                    while (e < end && is_sentence_end([self characterAtIndex:e])) e++;
                    if (e == end || is_blank([self characterAtIndex:e])) break;
                }
            }
            NSUInteger tail = e;
            while (tail < end && is_blank([self characterAtIndex:tail])) tail++;
            sub = NSMakeRange(s, e - s);
            enclosing = NSMakeRange(i, tail - i);
        } else {
            NSUInteger s, e, contents;
            [self getLineStart:&s end:&e contentsEnd:&contents forRange:NSMakeRange(i, 0)];
            s = MAX(s, range.location);
            e = MIN(e, end);
            contents = MIN(contents, end);
            sub = NSMakeRange(s, contents - s);
            enclosing = NSMakeRange(s, e - s);
        }
        if (count == cap) pieces = realloc(pieces, (cap *= 2) * sizeof *pieces);
        pieces[count][0] = sub;
        pieces[count][1] = enclosing;
        count++;
        i = MAX(NSMaxRange(enclosing), i + 1);
    }
    BOOL reverse = (opts & NSStringEnumerationReverse) != 0, stop = NO;
    for (NSUInteger k = 0; k < count && !stop; k++) {
        NSRange *pair = pieces[reverse ? count - 1 - k : k];
        NSString *text = (opts & NSStringEnumerationSubstringNotRequired) ? nil : [self substringWithRange:pair[0]];
        block(text, pair[0], pair[1], &stop);
    }
    free(pieces);
}
- (void)enumerateLinesUsingBlock:(void (^)(NSString *, BOOL *))block {
    [self enumerateSubstringsInRange:NSMakeRange(0, self.length) options:NSStringEnumerationByLines
                          usingBlock:^(NSString *line, NSRange r, NSRange e, BOOL *stop) { block(line, stop); }];
}
- (NSString *)stringByAddingPercentEncodingWithAllowedCharacters:(NSCharacterSet *)allowed {
    const unsigned char *in = (const unsigned char *)self.UTF8String;
    if (!in) return nil;
    NSMutableString *out = [NSMutableString string];
    for (; *in; in++) {
        if (*in < 0x80 && [allowed characterIsMember:*in]) [out appendFormat:@"%c", *in];
        else [out appendFormat:@"%%%02X", *in];
    }
    return out;
}
- (NSString *)stringByRemovingPercentEncoding {
    const char *in = self.UTF8String;
    if (!in) return nil;
    size_t n = strlen(in), o = 0;
    char *out = malloc(n + 1);
    for (size_t i = 0; i < n; i++) {
        if (in[i] != '%') {
            out[o++] = in[i];
            continue;
        }
        if (i + 2 >= n + 0 || !isxdigit((unsigned char)in[i + 1]) || !isxdigit((unsigned char)in[i + 2])) {
            free(out);
            return nil;
        }
        char hex[3] = {in[i + 1], in[i + 2], 0};
        out[o++] = (char)strtol(hex, NULL, 16);
        i += 2;
    }
    out[o] = 0;
    NSString *r = [[NSString alloc] initWithBytes:out length:o encoding:NSUTF8StringEncoding];
    free(out);
    return r;
}
- (BOOL)containsString:(NSString *)s { return [self rangeOfString:s].location != NSNotFound; }

- (NSString *)substringWithRange:(NSRange)range {
    check_range(self, range, "substringWithRange:");
    if (range.length == 0) return @"";
    unichar *chars = malloc(range.length * sizeof(unichar));
    [self getCharacters:chars range:range];
    NSString *s = [[NSString alloc] initWithCharacters:chars length:range.length];
    free(chars);
    return s;
}
- (NSString *)substringFromIndex:(NSUInteger)from {
    check_index(self, from, "substringFromIndex:");
    return [self substringWithRange:NSMakeRange(from, self.length - from)];
}
- (NSString *)substringToIndex:(NSUInteger)to {
    check_index(self, to, "substringToIndex:");
    return [self substringWithRange:NSMakeRange(0, to)];
}
- (NSString *)stringByAppendingString:(NSString *)other {
    if (!other) BNRaise("NSInvalidArgumentException", "-[NSString stringByAppendingString:]: nil argument");
    CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, CFS(self));
    CFStringAppend(m, CFS(other));
    CFStringRef frozen = CFStringCreateCopy(NULL, m);
    CFRelease(m);
    return (__bridge_transfer NSString *)frozen;
}
- (NSString *)stringByAppendingFormat:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *tail = format_string(format, ap, NO);
    va_end(ap);
    return [self stringByAppendingString:tail];
}
- (NSArray *)componentsSeparatedByString:(NSString *)separator {
    NSUInteger n = self.length, m = separator.length;
    if (!m || m > n) return [NSArray arrayWithObject:[self copy]];
    NSMutableArray *parts = [NSMutableArray array];
    unichar *hay = malloc(n * sizeof(unichar)), *pin = malloc(m * sizeof(unichar));
    [self getCharacters:hay range:NSMakeRange(0, n)];
    [separator getCharacters:pin range:NSMakeRange(0, m)];
    NSUInteger start = 0;
    for (;;) {
        NSRange hit = find_chars(hay, start, n, pin, m, 0);
        NSUInteger end = hit.location == NSNotFound ? n : hit.location;
        [parts addObject:end > start ? [[NSString alloc] initWithCharacters:hay + start length:end - start] : @""];
        if (hit.location == NSNotFound) break;
        start = end + m;
    }
    free(hay);
    free(pin);
    return [parts copy];
}
- (NSString *)stringByReplacingCharactersInRange:(NSRange)range withString:(NSString *)replacement {
    check_range(self, range, "stringByReplacingCharactersInRange:withString:");
    if (!replacement) BNRaise("NSInvalidArgumentException", "-[NSString stringByReplacingCharactersInRange:withString:]: nil argument");
    NSMutableString *mutable = [self mutableCopy];
    [mutable replaceCharactersInRange:range withString:replacement];
    return [mutable copy];
}
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement {
    if (!target.length) return [self copy];
    return [[self componentsSeparatedByString:target] componentsJoinedByString:replacement];
}

/* A copy of the string that one of CFMutableString's editing calls changed. */
static NSString *edited(NSString *s, void (*edit)(CFMutableStringRef, CFLocaleRef)) {
    CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, CFS(s));
    edit(m, NULL);
    NSString *r = (__bridge_transfer NSString *)CFStringCreateCopy(NULL, m);
    CFRelease(m);
    return r;
}
static NSString *normalized(NSString *s, CFStringNormalizationForm form) {
    CFMutableStringRef m = CFStringCreateMutableCopy(NULL, 0, CFS(s));
    CFStringNormalize(m, form);
    NSString *r = (__bridge_transfer NSString *)CFStringCreateCopy(NULL, m);
    CFRelease(m);
    return r;
}
- (NSString *)lowercaseString { return edited(self, CFStringLowercase); }
- (NSString *)uppercaseString { return edited(self, CFStringUppercase); }
- (NSString *)capitalizedString { return edited(self, CFStringCapitalize); }
- (NSString *)decomposedStringWithCanonicalMapping { return normalized(self, kCFStringNormalizationFormD); }
- (NSString *)precomposedStringWithCanonicalMapping { return normalized(self, kCFStringNormalizationFormC); }
- (NSString *)decomposedStringWithCompatibilityMapping { return normalized(self, kCFStringNormalizationFormKD); }
- (NSString *)precomposedStringWithCompatibilityMapping { return normalized(self, kCFStringNormalizationFormKC); }

- (long long)longLongValue { const char *u = self.UTF8String; return u ? strtoll(u, NULL, 10) : 0; }
- (int)intValue {
    long long v = self.longLongValue;
    return v > 0x7fffffffLL ? 0x7fffffff : v < -0x80000000LL ? (int)-0x80000000LL : (int)v;
}
- (NSInteger)integerValue { return (NSInteger)self.longLongValue; }
- (double)doubleValue { const char *u = self.UTF8String; return u ? strtod(u, NULL) : 0.0; }
- (float)floatValue { return (float)self.doubleValue; }
- (BOOL)boolValue {
    const char *u = self.UTF8String;
    while (u && (*u == ' ' || *u == '\t')) u++;
    if (!u) return NO;
    if (*u == '+' || *u == '-') u++;
    while (*u == '0') u++;
    return *u == 'Y' || *u == 'y' || *u == 'T' || *u == 't' || (*u >= '1' && *u <= '9');
}

/* ---- paths ---- */
static NSString *strip_trailing_slashes(NSString *s) {
    NSUInteger n = s.length;
    while (n > 1 && [s characterAtIndex:n - 1] == '/') n--;
    return n == s.length ? s : [s substringToIndex:n];
}
- (NSString *)lastPathComponent {
    NSString *s = strip_trailing_slashes(self);
    NSRange slash = [s rangeOfString:@"/" options:NSBackwardsSearch];
    if (slash.location == NSNotFound || s.length == 1) return s;
    return [s substringFromIndex:slash.location + 1];
}
- (NSString *)stringByDeletingLastPathComponent {
    NSString *s = strip_trailing_slashes(self);
    NSRange slash = [s rangeOfString:@"/" options:NSBackwardsSearch];
    if (slash.location == NSNotFound) return @"";
    if (slash.location == 0) return @"/";
    return strip_trailing_slashes([s substringToIndex:slash.location]);
}
- (NSString *)pathExtension {
    NSString *last = self.lastPathComponent;
    NSRange dot = [last rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location == NSNotFound || dot.location == 0) return @"";
    return [last substringFromIndex:dot.location + 1];
}
- (NSString *)stringByDeletingPathExtension {
    NSString *s = strip_trailing_slashes(self);
    NSString *ext = s.pathExtension;
    if (!ext.length) return s;
    return [s substringToIndex:s.length - ext.length - 1];
}
- (NSString *)stringByAppendingPathComponent:(NSString *)component {
    if (!self.length) return [component copy];
    if (!component.length) return [self copy];
    NSString *base = strip_trailing_slashes(self);
    while (component.length > 0 && [component hasPrefix:@"/"]) component = [component substringFromIndex:1];
    component = strip_trailing_slashes(component);
    if (!component.length) return [base copy];
    if ([base isEqualToString:@"/"]) return [base stringByAppendingString:component];
    return [NSString stringWithFormat:@"%@/%@", base, component];
}
- (NSString *)stringByAppendingPathExtension:(NSString *)extension {
    return [NSString stringWithFormat:@"%@.%@", strip_trailing_slashes(self), extension];
}
@end

@implementation NSMutableString (Foundation)
+ (instancetype)stringWithCapacity:(NSUInteger)capacity { return [[self alloc] initWithCapacity:capacity]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return (__bridge_transfer id)CFStringCreateMutable(NULL, 0); }
- (void)appendString:(NSString *)s {
    if (!s) BNRaise("NSInvalidArgumentException", "-[NSMutableString appendString:]: nil argument");
    CFStringAppend((__bridge CFMutableStringRef)self, CFS(s));
}
- (void)appendFormat:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    char *utf8 = BNFormatUTF8(format, ap);
    va_end(ap);
    CFStringAppendCString((__bridge CFMutableStringRef)self, utf8, kCFStringEncodingUTF8);
    free(utf8);
}
- (void)setString:(NSString *)s {
    if (!s) BNRaise("NSInvalidArgumentException", "-[NSMutableString setString:]: nil argument");
    CFStringSetString((__bridge CFMutableStringRef)self, CFS(s));
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)s {
    check_range(self, range, "replaceCharactersInRange:withString:");
    if (!s) BNRaise("NSInvalidArgumentException", "-[NSMutableString replaceCharactersInRange:withString:]: nil argument");
    CFStringReplace((__bridge CFMutableStringRef)self, CFRangeMake((CFIndex)range.location, (CFIndex)range.length), CFS(s));
}
- (void)insertString:(NSString *)s atIndex:(NSUInteger)index {
    [self replaceCharactersInRange:NSMakeRange(index, 0) withString:s];
}
- (void)deleteCharactersInRange:(NSRange)range {
    check_range(self, range, "deleteCharactersInRange:");
    CFStringDelete((__bridge CFMutableStringRef)self, CFRangeMake((CFIndex)range.location, (CFIndex)range.length));
}
/* Replaces each match of target in range and returns how many: forward
 * from the range's start, or from its end with NSBackwardsSearch (they
 * differ for overlapping matches: "aaa" with "aa" gives "Xa" or "aX"),
 * anchored ones each where the last ended ("abab" anchored: "XX"); a
 * regular expression with NSRegularExpressionSearch, its replacement a
 * template ("$1"). */
- (NSUInteger)replaceOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                 options:(NSStringCompareOptions)options range:(NSRange)range {
    if (!target || !replacement)
        BNRaise("NSInvalidArgumentException", "-[NSMutableString replaceOccurrencesOfString:withString:options:range:]: nil argument");
    check_range(self, range, "replaceOccurrencesOfString:withString:options:range:");
    if (options & NSRegularExpressionSearch) {
        NSRegularExpressionOptions ro = (options & NSCaseInsensitiveSearch) ? NSRegularExpressionCaseInsensitive : 0;
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:target options:ro error:NULL];
        if (!re) return 0;
        NSMatchingOptions mo = (options & NSAnchoredSearch) ? NSMatchingAnchored : 0;
        return [re replaceMatchesInString:self options:mo range:range withTemplate:replacement];
    }
    if (!target.length) return 0;
    NSStringCompareOptions find = options & ~(NSStringCompareOptions)NSBackwardsSearch;
    NSUInteger count = 0, start = range.location, end = NSMaxRange(range);
    if (options & NSBackwardsSearch) {
        while (end > start) {
            NSRange r = [self rangeOfString:target options:find | NSBackwardsSearch range:NSMakeRange(start, end - start)];
            if (r.location == NSNotFound) break;
            [self replaceCharactersInRange:r withString:replacement];
            count++;
            end = r.location;
        }
        return count;
    }
    while (start < end) {
        NSRange r = [self rangeOfString:target options:find range:NSMakeRange(start, end - start)];
        if (r.location == NSNotFound) break;
        [self replaceCharactersInRange:r withString:replacement];
        count++;
        start = r.location + replacement.length;
        end = end - r.length + replacement.length;
    }
    return count;
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFStringCreateCopy(NULL, CFS(self)); }
@end

/* ---- CFString's formatting, which is NSString's (see format.c) ---------------- */

CFStringRef bitten_CFStringFormat(CFStringRef format, va_list args) {
    return (__bridge_retained CFStringRef)format_string((__bridge NSString *)format, args, NO);
}
