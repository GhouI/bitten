/* NSCharacterSet: a bitmap for each of Unicode's 17 planes that has members.
 * The ready-made sets are the general categories Apple's documentation names,
 * from the host's ICU. Without ICU they cover the first plane, by blocks. */
#import "FoundationInternal.h"

enum { PLANE = 8192, PLANES = 17, LAST = 0x10ffff };
@interface NSCharacterSet () {
  @public
    uint8_t *_planes[PLANES]; /* NULL without members; the shared `full` with all of them */
}
@end

static uint8_t full[PLANE];
__attribute__((constructor)) static void fill(void) { memset(full, 0xff, sizeof full); }

static BOOL has(NSCharacterSet *s, uint32_t c) {
    const uint8_t *plane = c <= LAST ? s->_planes[c >> 16] : NULL;
    return plane && (plane[(c & 0xffff) >> 3] >> (c & 7)) & 1;
}
/* A plane's bitmap to write in. */
static uint8_t *own(NSCharacterSet *s, uint32_t plane) {
    uint8_t *bits = s->_planes[plane];
    if (bits && bits != full) return bits;
    uint8_t *mine = calloc(1, PLANE);
    if (bits) memset(mine, 0xff, PLANE);
    return s->_planes[plane] = mine;
}
static void set_plane(NSCharacterSet *s, uint32_t plane, uint8_t *bits) {
    if (s->_planes[plane] != full && s->_planes[plane] != bits) free(s->_planes[plane]);
    s->_planes[plane] = bits;
}
/* An empty or a full plane has one form, so that equal sets look alike. */
static void tidy(NSCharacterSet *s) {
    static const uint8_t empty[PLANE];
    for (uint32_t p = 0; p < PLANES; p++) {
        uint8_t *bits = s->_planes[p];
        if (!bits || bits == full) continue;
        if (!memcmp(bits, empty, PLANE)) set_plane(s, p, NULL);
        else if (!memcmp(bits, full, PLANE)) set_plane(s, p, full);
    }
}
static void set_range(NSCharacterSet *s, uint32_t c, uint32_t past, BOOL on) {
    while (c < past && c <= LAST) {
        uint32_t end = (c | 0xffff) + 1;
        if (!(c & 0xffff) && past >= end) {
            set_plane(s, c >> 16, on ? full : NULL);
            c = end;
            continue;
        }
        uint8_t *bits = own(s, c >> 16);
        for (; c < past && c < end; c++) {
            uint8_t bit = (uint8_t)(1 << (c & 7)), *at = bits + ((c & 0xffff) >> 3);
            *at = on ? *at | bit : *at & (uint8_t)~bit;
        }
    }
}
static void set_ns_range(NSCharacterSet *s, NSRange r, BOOL on) {
    if (r.location > LAST || !r.length) return;
    set_range(s, (uint32_t)r.location, (uint32_t)(r.location + MIN(r.length, LAST + 1 - r.location)), on);
    tidy(s);
}
static void set_string(NSCharacterSet *s, NSString *string, BOOL on) {
    NSUInteger n = string.length;
    for (NSUInteger i = 0; i < n;) {
        NSUInteger length;
        uint32_t c = BNCharacterAt(string, i, n, &length);
        set_range(s, c, c + 1, on);
        i += length;
    }
    tidy(s);
}
static void copy_planes(NSCharacterSet *to, NSCharacterSet *from) {
    for (uint32_t p = 0; p < PLANES; p++) {
        uint8_t *bits = from->_planes[p];
        set_plane(to, p, NULL);
        if (bits && bits != full) memcpy(own(to, p), bits, PLANE);
        else to->_planes[p] = bits;
    }
}
static void invert(NSCharacterSet *s) {
    for (uint32_t p = 0; p < PLANES; p++) {
        uint8_t *bits = s->_planes[p];
        if (!bits || bits == full) s->_planes[p] = bits ? NULL : full;
        else for (int i = 0; i < PLANE; i++) bits[i] = (uint8_t)~bits[i];
    }
}

/* ---- the ready-made sets ---- */

/* Unicode's general categories, as ICU numbers them. */
enum {
    Cn = 1 << 0, Lu = 1 << 1, Ll = 1 << 2, Lt = 1 << 3, Lm = 1 << 4, Lo = 1 << 5, Mn = 1 << 6, Me = 1 << 7, Mc = 1 << 8, Nd = 1 << 9,
    Nl = 1 << 10, No = 1 << 11, Cc = 1 << 15, Cf = 1 << 16, Cs = 1 << 18, Pd = 1 << 19, Ps = 1 << 20, Pe = 1 << 21, Pc = 1 << 22,
    Po = 1 << 23, Sm = 1 << 24, Sc = 1 << 25, Sk = 1 << 26, So = 1 << 27, Pi = 1 << 28, Pf = 1 << 29,
    M = Mn | Me | Mc, L = Lu | Ll | Lt | Lm | Lo | M, N = Nd | Nl | No, P = Pd | Ps | Pe | Pc | Po | Pi | Pf, SYMBOLS = Sm | Sc | Sk | So,
    CONTROLS = Cc | Cf, UPPER = Lu | Lt, UNASSIGNED = Cn | Cs,
};
Boolean bitten_characters_in_categories(uint32_t wanted, void (*add)(void *, uint32_t, uint32_t), void *context); /* CoreFoundation's charset.c */
Boolean bitten_is_decomposable(uint32_t character);                                                               /* and string_ops.c */
static void add_range(void *set, uint32_t from, uint32_t past) { set_range((__bridge NSCharacterSet *)set, from, past, YES); }

static BOOL is_space(unichar c) { return c == ' ' || c == '\t' || c == 0xa0 || c == 0x1680 || (c >= 0x2000 && c <= 0x200a) || c == 0x202f || c == 0x205f || c == 0x3000; }
static BOOL is_newline(unichar c) { return (c >= 0x0a && c <= 0x0d) || c == 0x85 || c == 0x2028 || c == 0x2029; }
static BOOL is_upper(unichar c) { return (c >= 'A' && c <= 'Z') || (c >= 0xc0 && c <= 0xde && c != 0xd7); }
static BOOL is_lower(unichar c) { return (c >= 'a' && c <= 'z') || (c >= 0xdf && c <= 0xff && c != 0xf7); }
static BOOL is_punct(unichar c) {
    return (c >= 0x21 && c <= 0x2f && c != '$' && c != '+') || (c >= 0x3a && c <= 0x40 && c != '<' && c != '=' && c != '>') ||
           (c >= 0x5b && c <= 0x60 && c != '^' && c != '`') || c == '{' || c == '}' || c == 0xa1 || c == 0xa7 || c == 0xab ||
           c == 0xb6 || c == 0xb7 || c == 0xbb || c == 0xbf || (c >= 0x2010 && c <= 0x2027) || (c >= 0x3001 && c <= 0x3003);
}
static BOOL is_letter(unichar c) {
    if (c < 0x80) return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
    if (c < 0xc0) return c == 0xaa || c == 0xb5 || c == 0xba;
    if (c == 0xd7 || c == 0xf7) return NO;
    if (c >= 0x2000 && c <= 0x2bff) return NO; /* punctuation, symbols, arrows, math */
    if (c >= 0x3000 && c <= 0x303f) return NO; /* CJK punctuation */
    if (c >= 0xd800 && c <= 0xf8ff) return NO; /* surrogates, private use */
    if (c >= 0xfe00) return c >= 0xff21 && c <= 0xffdc;
    return YES;
}


static NSCharacterSet *build(uint32_t categories, BOOL (*test)(unichar)) {
    NSCharacterSet *s = [NSCharacterSet new];
    if (!categories || !bitten_characters_in_categories(categories, add_range, (__bridge void *)s))
        for (uint32_t c = 0; test && c < 0x10000; c++) if (test((unichar)c)) set_range(s, c, c + 1, YES);
    tidy(s);
    return s;
}
static BOOL t_ws(unichar c) { return is_space(c); }
static BOOL t_wsnl(unichar c) { return is_space(c) || is_newline(c); }
static BOOL t_digit(unichar c) { return c >= '0' && c <= '9'; }
static BOOL t_alnum(unichar c) { return is_letter(c) || (c >= '0' && c <= '9'); }
static BOOL t_control(unichar c) { return c < 0x20 || (c >= 0x7f && c <= 0x9f); }
static BOOL t_symbol(unichar c) {
    return c == '$' || c == '+' || c == '<' || c == '=' || c == '>' || c == '^' || c == '`' || c == '|' || c == '~' ||
           (c >= 0xa2 && c <= 0xa6) || c == 0xa8 || c == 0xa9 || c == 0xac || c == 0xae || (c >= 0xaf && c <= 0xb4) ||
           c == 0xb8 || c == 0xd7 || c == 0xf7 || (c >= 0x20a0 && c <= 0x20cf) || (c >= 0x2100 && c <= 0x27bf);
}
static BOOL t_nonbase(unichar c) { return (c >= 0x0300 && c <= 0x036f) || (c >= 0x1ab0 && c <= 0x1aff) || (c >= 0x20d0 && c <= 0x20ff); }
static BOOL t_illegal(unichar c) { return (c >= 0xd800 && c <= 0xdfff) || c == 0xfffe || c == 0xffff; }
static BOOL url_unreserved(unichar c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || (c && c < 0x80 && strchr("-._~!$&'()*+,;=", c));
}
static BOOL t_url_user(unichar c) { return url_unreserved(c); }
static BOOL t_url_host(unichar c) { return url_unreserved(c) || c == ':' || c == '[' || c == ']'; }
static BOOL t_url_path(unichar c) { return url_unreserved(c) || c == ':' || c == '@' || c == '/'; }
static BOOL t_url_query(unichar c) { return t_url_path(c) || c == '?'; }

#define SHARED(name, make)                                   \
    +(NSCharacterSet *)name {                                \
        static NSCharacterSet *shared;                       \
        @synchronized([NSCharacterSet class]) {              \
            if (!shared) shared = make;                      \
        }                                                    \
        /* NSMutableCharacterSet's are the caller's to change */ \
        return self == [NSCharacterSet class] ? shared : [shared mutableCopy]; \
    }
static NSCharacterSet *decomposable(void) {
    NSCharacterSet *s = [NSCharacterSet new];
    for (uint32_t c = 0xa0; c < 0x30000; c++) if (bitten_is_decomposable(c)) set_range(s, c, c + 1, YES);
    tidy(s);
    return s;
}

@implementation NSCharacterSet
SHARED(whitespaceCharacterSet, build(0, t_ws))
SHARED(whitespaceAndNewlineCharacterSet, build(0, t_wsnl))
SHARED(newlineCharacterSet, build(0, is_newline))
SHARED(decimalDigitCharacterSet, build(Nd, t_digit))
SHARED(letterCharacterSet, build(L, is_letter))
SHARED(alphanumericCharacterSet, build(L | N, t_alnum))
SHARED(uppercaseLetterCharacterSet, build(UPPER, is_upper))
SHARED(lowercaseLetterCharacterSet, build(Ll, is_lower))
SHARED(punctuationCharacterSet, build(P, is_punct))
SHARED(symbolCharacterSet, build(SYMBOLS, t_symbol))
SHARED(nonBaseCharacterSet, build(M, t_nonbase))
/* What Unicode has not defined yet, as of the host's version of it. */
SHARED(illegalCharacterSet, build(UNASSIGNED, t_illegal))
SHARED(capitalizedLetterCharacterSet, build(Lt, NULL))
SHARED(decomposableCharacterSet, decomposable())
SHARED(controlCharacterSet, build(CONTROLS, t_control))
SHARED(URLUserAllowedCharacterSet, build(0, t_url_user))
SHARED(URLPasswordAllowedCharacterSet, build(0, t_url_user))
SHARED(URLHostAllowedCharacterSet, build(0, t_url_host))
SHARED(URLPathAllowedCharacterSet, build(0, t_url_path))
SHARED(URLQueryAllowedCharacterSet, build(0, t_url_query))
SHARED(URLFragmentAllowedCharacterSet, build(0, t_url_query))
+ (instancetype)characterSetWithCharactersInString:(NSString *)string {
    NSCharacterSet *s = [self new];
    set_string(s, string, YES);
    return s;
}
+ (instancetype)characterSetWithRange:(NSRange)range {
    NSCharacterSet *s = [self new];
    set_ns_range(s, range, YES);
    return s;
}
- (void)dealloc {
    for (uint32_t p = 0; p < PLANES; p++) set_plane(self, p, NULL);
}
- (BOOL)characterIsMember:(unichar)c { return has(self, c); }
- (BOOL)longCharacterIsMember:(uint32_t)c { return has(self, c); }
- (NSCharacterSet *)invertedSet {
    NSCharacterSet *s = [NSCharacterSet new];
    copy_planes(s, self);
    invert(s);
    return s;
}
- (id)copyWithZone:(NSZone *)zone {
    NSCharacterSet *s = [NSCharacterSet new];
    copy_planes(s, self);
    return s;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    NSMutableCharacterSet *s = [NSMutableCharacterSet new];
    copy_planes(s, self);
    return s;
}
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSCharacterSet class]]) return NO;
    uint8_t **theirs = ((NSCharacterSet *)other)->_planes;
    for (uint32_t p = 0; p < PLANES; p++)
        if (_planes[p] != theirs[p] && (!_planes[p] || !theirs[p] || memcmp(_planes[p], theirs[p], PLANE))) return NO;
    return YES;
}
- (NSUInteger)hash {
    NSUInteger h = 0;
    for (uint32_t p = 0; p < PLANES; p++)
        for (int i = 0; _planes[p] && i < PLANE; i += 8) h = h * 31 + *(const uint64_t *)(_planes[p] + i);
    return h;
}
/* 8192 bytes for the first plane, then for each other plane with members its
 * number and its own 8192. */
- (NSData *)bitmapRepresentation {
    NSMutableData *data = [NSMutableData dataWithLength:PLANE];
    if (_planes[0]) memcpy(data.mutableBytes, _planes[0], PLANE);
    for (uint8_t p = 1; p < PLANES; p++) {
        if (!_planes[p]) continue;
        [data appendBytes:&p length:1];
        [data appendBytes:_planes[p] length:PLANE];
    }
    return data;
}
+ (NSCharacterSet *)characterSetWithBitmapRepresentation:(NSData *)data {
    NSCharacterSet *s = [self new];
    const uint8_t *bytes = data.bytes;
    if (data.length) memcpy(own(s, 0), bytes, MIN(data.length, (NSUInteger)PLANE));
    for (NSUInteger at = PLANE; at + 1 + PLANE <= data.length; at += 1 + PLANE)
        if (bytes[at] && bytes[at] < PLANES) memcpy(own(s, bytes[at]), bytes + at + 1, PLANE);
    tidy(s);
    return s;
}
+ (NSCharacterSet *)characterSetWithContentsOfFile:(NSString *)path {
    NSData *data = [path.pathExtension isEqualToString:@"bitmap"] ? [NSData dataWithContentsOfFile:path] : nil;
    return data ? [self characterSetWithBitmapRepresentation:data] : nil;
}
- (BOOL)hasMemberInPlane:(uint8_t)plane { return plane < PLANES && _planes[plane]; }
- (BOOL)isSupersetOfSet:(NSCharacterSet *)other {
    for (uint32_t p = 0; p < PLANES; p++) {
        const uint8_t *mine = _planes[p], *theirs = other->_planes[p];
        for (int i = 0; theirs && i < PLANE; i++) if (theirs[i] & ~(mine ? mine[i] : 0)) return NO;
    }
    return YES;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.bitmapRepresentation forKey:@"NSCharacterSetData"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    return (id)[[self class] characterSetWithBitmapRepresentation:[coder decodeObjectOfClass:[NSData class] forKey:@"NSCharacterSetData"]];
}
@end

@implementation NSMutableCharacterSet
- (void)addCharactersInString:(NSString *)string { set_string(self, string, YES); }
- (void)removeCharactersInString:(NSString *)string { set_string(self, string, NO); }
- (void)addCharactersInRange:(NSRange)range { set_ns_range(self, range, YES); }
- (void)removeCharactersInRange:(NSRange)range { set_ns_range(self, range, NO); }
- (void)formUnionWithCharacterSet:(NSCharacterSet *)other {
    for (uint32_t p = 0; p < PLANES; p++) {
        const uint8_t *theirs = other->_planes[p];
        if (!theirs || _planes[p] == full) continue;
        uint8_t *mine = own(self, p);
        for (int i = 0; i < PLANE; i++) mine[i] |= theirs[i];
    }
    tidy(self);
}
- (void)formIntersectionWithCharacterSet:(NSCharacterSet *)other {
    for (uint32_t p = 0; p < PLANES; p++) {
        const uint8_t *theirs = other->_planes[p];
        if (!_planes[p] || theirs == full) continue;
        if (!theirs) { set_plane(self, p, NULL); continue; }
        uint8_t *mine = own(self, p);
        for (int i = 0; i < PLANE; i++) mine[i] &= theirs[i];
    }
    tidy(self);
}
- (void)invert { invert(self); }
@end

@implementation NSString (CharacterSets)
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set {
    return [self rangeOfCharacterFromSet:set options:0 range:NSMakeRange(0, self.length)];
}
- (NSString *)stringByTrimmingCharactersInSet:(NSCharacterSet *)set {
    NSUInteger start = 0, end = self.length, length;
    while (start < end && BNSetHas(set, BNCharacterAt(self, start, end, &length))) start += length;
    while (end > start && BNSetHas(set, BNCharacterBefore(self, end, start, &length))) end -= length;
    return [self substringWithRange:NSMakeRange(start, end - start)];
}
- (NSArray<NSString *> *)componentsSeparatedByCharactersInSet:(NSCharacterSet *)set {
    NSMutableArray *parts = [NSMutableArray array];
    NSUInteger n = self.length, start = 0, length;
    for (NSUInteger i = 0; i < n; i += length) {
        if (!BNSetHas(set, BNCharacterAt(self, i, n, &length))) continue;
        [parts addObject:[self substringWithRange:NSMakeRange(start, i - start)]];
        start = i + length;
    }
    [parts addObject:[self substringFromIndex:start]];
    return parts;
}
- (NSString *)stringByPaddingToLength:(NSUInteger)length withString:(NSString *)pad startingAtIndex:(NSUInteger)index {
    NSUInteger n = self.length;
    if (length <= n) return [self substringToIndex:length];
    if (!pad.length) BNRaise("NSInvalidArgumentException", "-[NSString stringByPaddingToLength:withString:startingAtIndex:]: empty pad string");
    NSMutableString *s = [self mutableCopy];
    while (s.length < length) {
        unichar c = [pad characterAtIndex:index++ % pad.length];
        [s appendString:[[NSString alloc] initWithCharacters:&c length:1]];
    }
    return s;
}
@end
