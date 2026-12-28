/* CoreServices' Unicode collation (UCCreateCollator and friends), which Qt
 * and older C programs sort text with. A collation key has three levels:
 * the letters without case or accents, then the accents, then the case, so
 * "cote" < "Cote" < "coté" < "cotes". Letters order by code point within
 * punctuation, digits and letters; languages' own orders are not applied. */
#import "FoundationInternal.h"
#include <stdlib.h>

typedef int32_t OSStatus;
typedef uint32_t UCCollationValue;
enum { kCaseInsensitive = 1 << 3, kDiacriticInsensitive = 1 << 4, kPunctuationSignificant = 1 << 15, kDigitsAsNumber = 1 << 17 };
enum { paramErr = -50, kUCOutputBufferTooSmall = -25340 };

@interface NSString (BittenNormal) /* NSClassicExtras.m */
- (NSString *)decomposedStringWithCanonicalMapping;
@end

struct collator { uint32_t options; };

OSStatus LocaleRefFromLocaleString(const char *name, void **locale) {
    if (!locale) return paramErr;
    *locale = (void *)1; /* the one locale; never dereferenced */
    return 0;
}
OSStatus UCCreateCollator(void *locale, uint32_t variant, uint32_t options, struct collator **out) {
    if (!out) return paramErr;
    struct collator *c = malloc(sizeof *c);
    if (!c) return -108; /* memFullErr */
    c->options = options;
    *out = c;
    return 0;
}
OSStatus UCDisposeCollator(struct collator **c) {
    if (!c) return paramErr;
    free(*c);
    *c = NULL;
    return 0;
}

static BOOL is_mark(uint32_t c) { /* combining marks a decomposition gives */
    return (c >= 0x300 && c <= 0x36f) || (c >= 0x1ab0 && c <= 0x1aff) || (c >= 0x1dc0 && c <= 0x1dff) || (c >= 0x20d0 && c <= 0x20ff) ||
           (c >= 0xfe20 && c <= 0xfe2f);
}
static void add(NSMutableData *d, uint32_t v) { [d appendBytes:&v length:sizeof v]; }
static NSData *collation_key(uint32_t options, const unichar *text, NSUInteger n) {
    static NSCharacterSet *letters, *digits;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        letters = [NSCharacterSet letterCharacterSet];
        digits = [NSCharacterSet decimalDigitCharacterSet];
    });
    NSString *s = [[NSString alloc] initWithCharacters:text length:n];
    s = s.decomposedStringWithCanonicalMapping;
    NSString *folded = s.lowercaseString;
    /* lower case can change the length (a dotted capital I); then case is not told apart */
    BOOL cased = folded.length == s.length;
    NSMutableData *primary = [NSMutableData data], *accents = [NSMutableData data], *cases = [NSMutableData data];
    for (NSUInteger i = 0; i < folded.length; i++) {
        uint32_t c = [folded characterAtIndex:i], upper = cased && [s characterAtIndex:i] != c;
        BOOL pair = c >= 0xd800 && c < 0xdc00 && i + 1 < folded.length;
        if (pair) {
            c = 0x10000 + ((c - 0xd800) << 10) + (uint32_t)([folded characterAtIndex:++i] - 0xdc00);
            if (cased) upper |= [s characterAtIndex:i] != [folded characterAtIndex:i];
        }
        if (accents.length && is_mark(c)) {
            add(accents, c);
            continue;
        }
        BOOL letter = pair || [letters characterIsMember:(unichar)c], digit = !letter && [digits characterIsMember:(unichar)c];
        if (!letter && !digit && !(options & kPunctuationSignificant)) continue;
        if (digit && c <= '9' && (options & kDigitsAsNumber)) {
            /* a run of digits: how long it is without leading zeros, then the digits */
            NSUInteger end = i;
            while (end < folded.length && [folded characterAtIndex:end] >= '0' && [folded characterAtIndex:end] <= '9') end++;
            while (i + 1 < end && [folded characterAtIndex:i] == '0') i++;
            add(primary, 2u << 24 | (uint32_t)(end - i));
            for (; i < end; i++) add(primary, 2u << 24 | [folded characterAtIndex:i]);
            i--;
        } else add(primary, (letter ? 3u : digit ? 2u : 1u) << 24 | c);
        add(accents, 1);
        add(cases, upper ? 2 : 1);
    }
    if (!(options & kDiacriticInsensitive)) {
        add(primary, 0);
        [primary appendData:accents];
    }
    if (!(options & kCaseInsensitive)) {
        add(primary, 0);
        [primary appendData:cases];
    }
    return primary;
}

OSStatus UCCompareCollationKeys(const UCCollationValue *a, unsigned long na, const UCCollationValue *b, unsigned long nb,
                                Boolean *same, int32_t *order) {
    int32_t r = 0;
    for (unsigned long i = 0; !r && i < na && i < nb; i++) r = a[i] < b[i] ? -1 : a[i] > b[i];
    if (!r) r = na < nb ? -1 : na > nb;
    if (same) *same = r == 0;
    if (order) *order = r;
    return 0;
}
OSStatus UCGetCollationKey(struct collator *c, const unichar *text, unsigned long n, unsigned long room, unsigned long *used,
                           UCCollationValue *out) {
    if (!c || (n && !text)) return paramErr;
    @autoreleasepool {
        NSData *key = collation_key(c->options, text, n);
        unsigned long count = key.length / sizeof(UCCollationValue);
        if (used) *used = count;
        if (count > room) return kUCOutputBufferTooSmall;
        memcpy(out, key.bytes, key.length);
        return 0;
    }
}
OSStatus UCCompareTextDefault(uint32_t options, const unichar *a, unsigned long na, const unichar *b, unsigned long nb,
                              Boolean *same, int32_t *order) {
    if ((na && !a) || (nb && !b)) return paramErr;
    @autoreleasepool {
        NSData *ka = collation_key(options, a, na), *kb = collation_key(options, b, nb);
        return UCCompareCollationKeys(ka.bytes, ka.length / sizeof(UCCollationValue), kb.bytes, kb.length / sizeof(UCCollationValue), same, order);
    }
}
OSStatus UCCompareText(struct collator *c, const unichar *a, unsigned long na, const unichar *b, unsigned long nb, Boolean *same,
                       int32_t *order) {
    return c ? UCCompareTextDefault(c->options, a, na, b, nb, same, order) : paramErr;
}
