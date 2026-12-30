/* NSString's encodings: bytes in and out of them, their names, which one a
 * file or some data is in; and the searches and path helpers built on them. */
#import "FoundationInternal.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <limits.h>
#include <sys/xattr.h>

NSString *const NSStringEncodingDetectionSuggestedEncodingsKey = @"NSStringEncodingDetectionSuggestedEncodingsKey";
NSString *const NSStringEncodingDetectionDisallowedEncodingsKey = @"NSStringEncodingDetectionDisallowedEncodingsKey";
NSString *const NSStringEncodingDetectionUseOnlySuggestedEncodingsKey = @"NSStringEncodingDetectionUseOnlySuggestedEncodingsKey";
NSString *const NSStringEncodingDetectionAllowLossyKey = @"NSStringEncodingDetectionAllowLossyKey";
NSString *const NSStringEncodingDetectionFromWindowsKey = @"NSStringEncodingDetectionFromWindowsKey";
NSString *const NSStringEncodingDetectionLossySubstitutionKey = @"NSStringEncodingDetectionLossySubstitutionKey";
NSString *const NSStringEncodingDetectionLikelyLanguageKey = @"NSStringEncodingDetectionLikelyLanguageKey";
NSStringTransform const NSStringTransformLatinToKatakana = @"Latin-Katakana";
NSStringTransform const NSStringTransformLatinToHiragana = @"Latin-Hiragana";
NSStringTransform const NSStringTransformLatinToHangul = @"Latin-Hangul";
NSStringTransform const NSStringTransformLatinToArabic = @"Latin-Arabic";
NSStringTransform const NSStringTransformLatinToHebrew = @"Latin-Hebrew";
NSStringTransform const NSStringTransformLatinToThai = @"Latin-Thai";
NSStringTransform const NSStringTransformLatinToCyrillic = @"Latin-Cyrillic";
NSStringTransform const NSStringTransformLatinToGreek = @"Latin-Greek";
NSStringTransform const NSStringTransformToLatin = @"Any-Latin";
NSStringTransform const NSStringTransformMandarinToLatin = @"Han-Latin";
NSStringTransform const NSStringTransformHiraganaToKatakana = @"Hiragana-Katakana";
NSStringTransform const NSStringTransformFullwidthToHalfwidth = @"Fullwidth-Halfwidth";
NSStringTransform const NSStringTransformToXMLHex = @"Any-Hex/XML";
NSStringTransform const NSStringTransformToUnicodeName = @"Any-Name";
NSStringTransform const NSStringTransformStripCombiningMarks = @"Strip Combining Marks";
NSStringTransform const NSStringTransformStripDiacritics = @"Strip Diacritics";
NSString *const NSCharacterConversionException = @"NSCharacterConversionException";
NSString *const NSParseErrorException = @"NSParseErrorException";

/* ---- bytes ---- */

/* The nearest thing `encoding` can write: without its accents, a plain quote
 * or dash for a typographic one, or a question mark. */
static NSString *nearest(NSString *piece, CFStringEncoding encoding) {
    static const struct { unichar c; const char *plain; } typographic[] = {
        {0x2018, "'"}, {0x2019, "'"}, {0x201a, "'"}, {0x201c, "\""}, {0x201d, "\""}, {0x201e, "\""}, {0x2010, "-"},
        {0x2011, "-"}, {0x2012, "-"}, {0x2013, "-"}, {0x2014, "-"}, {0x2026, "..."}, {0xa0, " "}, {0x2002, " "}, {0x2003, " "},
        {0x2009, " "}, {0x202f, " "}, {0xab, "<<"}, {0xbb, ">>"}, {0xc6, "AE"}, {0xe6, "ae"}, {0x152, "OE"}, {0x153, "oe"},
        {0xd8, "O"}, {0xf8, "o"}, {0x141, "L"}, {0x142, "l"}, {0xdf, "ss"}, {0x131, "i"}, {0xa9, "(C)"}, {0xae, "(R)"}, {0x2122, "(TM)"},
    };
    for (size_t i = 0; i < sizeof typographic / sizeof *typographic; i++)
        if ([piece characterAtIndex:0] == typographic[i].c) return @(typographic[i].plain);
    NSString *bare = [piece.decomposedStringWithCompatibilityMapping stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch
                                                                                         locale:nil];
    CFIndex used = 0, n = (CFIndex)bare.length;
    return n && CFStringGetBytes(CFS(bare), CFRangeMake(0, n), encoding, 0, false, NULL, 0, &used) == n ? bare : @"?";
}

/* How many UTF-16 units of `range` were written; *used the bytes they take.
 * With no buffer, only counts. Lossy, no character stops it. */
static CFIndex get_bytes(NSString *s, CFRange range, CFStringEncoding encoding, BOOL lossy, BOOL external, uint8_t *buffer, CFIndex max,
                         CFIndex *used) {
    CFIndex done = 0, total = 0;
    if (buffer && max <= 0) { *used = 0; return 0; }
    for (;;) {
        CFIndex n = 0;
        CFRange rest = CFRangeMake(range.location + done, range.length - done);
        CFIndex took = CFStringGetBytes(CFS(s), rest, encoding, 0, external && !done, buffer ? buffer + total : NULL, buffer ? max - total : 0, &n);
        done += took;
        total += n;
        if (!lossy || done == range.length || (buffer && total >= max)) break;
        NSRange piece = [s rangeOfComposedCharacterSequenceAtIndex:(NSUInteger)(range.location + done)];
        NSUInteger from = (NSUInteger)(range.location + done), to = MIN(NSMaxRange(piece), (NSUInteger)(range.location + range.length));
        NSString *text = [s substringWithRange:NSMakeRange(from, to - from)];
        CFIndex whole = 0, fits;
        /* it may only have run out of room */
        fits = CFStringGetBytes(CFS(text), CFRangeMake(0, (CFIndex)text.length), encoding, 0, false, NULL, 0, &whole);
        if (fits == (CFIndex)text.length) break;
        NSString *instead = nearest(text, encoding);
        CFRange all = CFRangeMake(0, (CFIndex)instead.length);
        CFStringGetBytes(CFS(instead), all, encoding, 0, false, NULL, 0, &whole);
        if (!whole || (buffer && whole > max - total)) break;
        CFStringGetBytes(CFS(instead), all, encoding, 0, false, buffer ? buffer + total : NULL, buffer ? max - total : 0, &n);
        total += n;
        done += (CFIndex)text.length;
        if (done == range.length) break;
    }
    *used = total;
    return done;
}

NSData *BNLossyData(NSString *string, NSStringEncoding e) {
    CFStringEncoding encoding = BNCFEncoding(e);
    if (CFStringGetMaximumSizeForEncoding(1, encoding) < 0) return nil;
    BOOL external = e == NSUTF16StringEncoding || e == NSUTF32StringEncoding;
    CFRange all = CFRangeMake(0, (CFIndex)string.length);
    CFIndex size = 0;
    get_bytes(string, all, encoding, YES, external, NULL, 0, &size);
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)size];
    if (size) get_bytes(string, all, encoding, YES, external, data.mutableBytes, size, &size);
    data.length = (NSUInteger)size;
    return [data copy];
}

/* ---- recognizing an encoding ---- */

static NSStringEncoding byte_order_mark(const uint8_t *b, NSUInteger n, NSUInteger *length) {
    *length = 0;
    if (n >= 4 && !memcmp(b, "\xff\xfe\0\0", 4)) { *length = 4; return NSUTF32LittleEndianStringEncoding; }
    if (n >= 4 && !memcmp(b, "\0\0\xfe\xff", 4)) { *length = 4; return NSUTF32BigEndianStringEncoding; }
    if (n >= 3 && !memcmp(b, "\xef\xbb\xbf", 3)) { *length = 3; return NSUTF8StringEncoding; }
    if (n >= 2 && !memcmp(b, "\xff\xfe", 2)) { *length = 2; return NSUTF16LittleEndianStringEncoding; }
    if (n >= 2 && !memcmp(b, "\xfe\xff", 2)) { *length = 2; return NSUTF16BigEndianStringEncoding; }
    return 0;
}

enum { NO_SCRIPT, LATIN, GREEK, CYRILLIC, HEBREW, ARABIC, THAI, KANA, HANGUL, HAN };
static int script_of(unichar c) {
    if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= 0xc0 && c < 0x250 && c != 0xd7 && c != 0xf7)) return LATIN;
    if (c >= 0x370 && c < 0x400) return GREEK;
    if (c >= 0x400 && c < 0x530) return CYRILLIC;
    if (c >= 0x590 && c < 0x600) return HEBREW;
    if (c >= 0x600 && c < 0x700) return ARABIC;
    if (c >= 0xe00 && c < 0xe80) return THAI;
    if ((c >= 0x3041 && c < 0x3100)) return KANA;
    if (c >= 0xac00 && c < 0xd7a4) return HANGUL;
    if (c >= 0x4e00 && c < 0xa000) return HAN;
    return NO_SCRIPT;
}
/* How much some decoded text looks like writing, per character: letters go
 * with letters of their own script, a capital starts a word, and control
 * characters, private ones and stray symbols do not turn up in words. */
static double plausibility(NSString *s, NSString *language) {
    NSUInteger n = MIN(s.length, (NSUInteger)4096), counted = 0;
    unichar *c = malloc(n * sizeof *c + 1);
    [s getCharacters:c range:NSMakeRange(0, n)];
    double score = 0;
    int scripts[HAN + 1] = {0};
    for (NSUInteger i = 0; i < n; i++) {
        unichar u = c[i];
        if (u < 0x80) {
            if (u < 32 && u != '\n' && u != '\r' && u != '\t' && u != 12 && u != 27) score -= 5;
            continue;
        }
        counted++;
        int script = script_of(u), before = i ? script_of(c[i - 1]) : NO_SCRIPT, after = i + 1 < n ? script_of(c[i + 1]) : NO_SCRIPT;
        scripts[script]++;
        if (u < 0xa0 || (u >= 0xe000 && u < 0xf900) || u == 0xfffd) { score -= 6; continue; }
        if (u >= 0xff61 && u < 0xffa0) { score -= .5; continue; } /* half-width kana: what other text looks like in Shift JIS */
        if (script == NO_SCRIPT) {
            BOOL usual = u == 0xa0 || u == 0xa7 || u == 0xa9 || u == 0xab || u == 0xbb || u == 0xb0 || u == 0xb7 || (u >= 0x2010 && u <= 0x2026) ||
                         u == 0x20ac || (u >= 0x3000 && u < 0x3020) || (u >= 0xff00 && u < 0xff61);
            score += usual ? (before && before == after && u < 0x3000 && u != 0x2019 && u != 0xb7 ? -1 : .8) : -1.5;
            continue;
        }
        double one = 1;
        if (script < KANA) {
            if ((before && before != script) || (after && after != script)) one -= 2;
            NSString *letter = [NSString stringWithCharacters:&u length:1];
            BOOL capital = ![letter.lowercaseString isEqualToString:letter];
            if (capital && before == script) {
                NSString *previous = [NSString stringWithCharacters:&c[i - 1] length:1];
                if (![previous.lowercaseString isEqualToString:previous]) one -= .3;
                else one -= 2;
            }
            if (script == LATIN) {
                /* the accented letters of the large languages, over those of the Baltic, the Balkans and Iceland */
                static const unichar usual[] = u"ÄÖÜäöüßàáâãçèéêëìíîïñòóôõùúûåæøÉÇÑÅÆØ";
                BOOL common = NO;
                for (const unichar *l = usual; *l; l++) common |= *l == u;
                if (!common) one -= u < 0x100 ? .5 : .35;
            }
        } else if (script == HAN) {
            /* the commonest characters fill the first half of the block's planes in every national set */
            one = u < 0x9fa6 ? 1 : 0;
        } else if (script == KANA) {
            one = 1.2;
        }
        score += one;
    }
    free(c);
    if (!counted) return 1;
    score /= (double)counted;
    static const struct { const char *language; int script; } usual[] = {
        {"ja", KANA}, {"ko", HANGUL}, {"zh", HAN}, {"ru", CYRILLIC}, {"uk", CYRILLIC}, {"bg", CYRILLIC}, {"el", GREEK}, {"he", HEBREW}, {"ar", ARABIC}, {"th", THAI},
    };
    for (size_t i = 0; language && i < sizeof usual / sizeof *usual; i++)
        if ([language hasPrefix:@(usual[i].language)]) score += scripts[usual[i].script] ? .5 : -.5;
    /* Japanese is never without kana, and only Korean has Hangul. */
    if (scripts[KANA] * 20 > scripts[HAN] && scripts[KANA]) score += .3;
    return score;
}

static NSString *decoded(NSData *data, NSStringEncoding e) {
    NSUInteger mark;
    NSStringEncoding said = byte_order_mark(data.bytes, data.length, &mark);
    if (mark && (said == e || (e == NSUTF16StringEncoding && mark == 2) || (e == NSUTF32StringEncoding && mark == 4)))
        return [[NSString alloc] initWithBytes:(const uint8_t *)data.bytes + mark length:data.length - mark encoding:said];
    return [[NSString alloc] initWithData:data encoding:e];
}
static BOOL looks_like_utf16(NSData *data, BOOL big) {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length, pairs = n / 2, zeros = 0, wrong = 0;
    if (!n || n % 2) return NO;
    for (NSUInteger i = 0; i < pairs; i++) {
        zeros += !b[2 * i + !big];
        wrong += !b[2 * i + big];
    }
    return zeros * 10 >= pairs * 3 && wrong * 20 <= pairs;
}
/* Every byte that `e` cannot read becomes `substitute`. */
static NSString *decoded_lossily(NSData *data, NSStringEncoding e, NSString *substitute) {
    const uint8_t *b = data.bytes;
    NSUInteger n = data.length, i = 0;
    NSMutableString *out = [NSMutableString string];
    while (i < n) {
        NSUInteger most = MIN((NSUInteger)4, n - i), took = 0;
        for (NSUInteger k = 1; k <= most && !took; k++) {
            NSString *s = [[NSString alloc] initWithBytes:b + i length:k encoding:e];
            if (s.length) { [out appendString:s]; took = k; }
        }
        if (!took) { [out appendString:substitute]; took = 1; }
        i += took;
    }
    return out;
}

/* ---- validated formats ---- */

static NSError *formatting_error(NSString *format, NSString *valid) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFormattingError userInfo:@{
        NSDebugDescriptionErrorKey : [NSString stringWithFormat:@"Format '%@' does not match expected '%@'", format, valid]}];
}

static id with_format(id self, NSString *format, NSString *valid, id locale, va_list args, NSError **error) {
    if (!BNFormatMatches(format, valid)) {
        if (error) *error = formatting_error(format, valid);
        return nil;
    }
    return locale ? [self initWithFormat:format locale:locale arguments:args] : [self initWithFormat:format arguments:args];
}

/* A path component, given the extension of `type` if it has none that is
 * one of that type's. */
static NSString *with_extension(NSString *path, UTType *type) {
    NSString *extension = type.preferredFilenameExtension, *has = path.pathExtension;
    if (!extension.length) return path;
    if (has.length && [[UTType typeWithFilenameExtension:has] conformsToType:type]) return path;
    return [path stringByAppendingPathExtension:extension];
}

@implementation NSString (NSStringEncodings)
+ (const NSStringEncoding *)availableStringEncodings {
    static NSStringEncoding *list;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const CFStringEncoding *all = CFStringGetListOfAvailableEncodings();
        size_t n = 0;
        while (all[n] != kCFStringEncodingInvalidId) n++;
        NSStringEncoding *made = calloc(n + 1, sizeof *made);
        for (size_t i = 0; i < n; i++) made[i] = CFStringConvertEncodingToNSStringEncoding(all[i]);
        list = made;
    });
    return list;
}
+ (NSString *)localizedNameOfStringEncoding:(NSStringEncoding)encoding {
    return (__bridge NSString *)CFStringGetNameOfEncoding(BNCFEncoding(encoding)) ?: @"";
}
- (NSUInteger)maximumLengthOfBytesUsingEncoding:(NSStringEncoding)enc {
    CFIndex n = CFStringGetMaximumSizeForEncoding((CFIndex)self.length, BNCFEncoding(enc));
    return n < 0 ? 0 : (NSUInteger)n;
}
- (BOOL)getBytes:(void *)buffer maxLength:(NSUInteger)max usedLength:(NSUInteger *)used encoding:(NSStringEncoding)encoding
         options:(NSStringEncodingConversionOptions)options range:(NSRange)range remainingRange:(NSRange *)leftover {
    NSUInteger length = self.length;
    if (range.location > length || range.length > length - range.location)
        BNRaise("NSRangeException", "-[NSString getBytes:maxLength:usedLength:encoding:options:range:remainingRange:]: range {%lu, %lu} out of bounds; string length %lu",
                (unsigned long)range.location, (unsigned long)range.length, (unsigned long)length);
    CFIndex n = 0, room = max > (NSUInteger)LONG_MAX ? LONG_MAX : (CFIndex)max;
    CFIndex done = get_bytes(self, CFRangeMake((CFIndex)range.location, (CFIndex)range.length), BNCFEncoding(encoding),
                             (options & NSStringEncodingConversionAllowLossy) != 0, (options & NSStringEncodingConversionExternalRepresentation) != 0,
                             buffer, room, &n);
    if (used) *used = done ? (NSUInteger)n : 0;
    if (leftover) *leftover = NSMakeRange(range.location + (NSUInteger)done, range.length - (NSUInteger)done);
    return done > 0 || range.length == 0;
}
- (instancetype)initWithCharactersNoCopy:(unichar *)characters length:(NSUInteger)length freeWhenDone:(BOOL)done {
    return [self initWithCharactersNoCopy:characters length:length deallocator:done ? ^(unichar *c, NSUInteger n) { free(c); } : (void (^)(unichar *, NSUInteger))nil];
}
/* The characters are copied, so the buffer goes back at once. */
- (instancetype)initWithCharactersNoCopy:(unichar *)chars length:(NSUInteger)length deallocator:(void (^)(unichar *, NSUInteger))deallocator {
    self = [self initWithCharacters:chars length:length];
    if (deallocator) deallocator(chars, length);
    return self;
}
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding
                        deallocator:(void (^)(void *, NSUInteger))deallocator {
    self = [self initWithBytes:bytes length:length encoding:encoding];
    if (self && deallocator) deallocator(bytes, length);
    return self;
}

/* The encoding of a file: its byte order mark's, the one its extended
 * attribute names ("utf-8;134217984"), or UTF-8 if it is that. */
+ (instancetype)stringWithContentsOfFile:(NSString *)path usedEncoding:(NSStringEncoding *)enc error:(NSError **)error {
    return [[self alloc] initWithContentsOfFile:path usedEncoding:enc error:error];
}
- (instancetype)initWithContentsOfFile:(NSString *)path usedEncoding:(NSStringEncoding *)enc error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfFile:path options:0 error:error];
    if (!data) return nil;
    NSUInteger mark;
    NSStringEncoding found = byte_order_mark(data.bytes, data.length, &mark);
    if (mark) {
        data = [data subdataWithRange:NSMakeRange(mark, data.length - mark)];
    } else {
        char said[128];
        ssize_t n = getxattr(path.fileSystemRepresentation, "com.apple.TextEncoding", said, sizeof said - 1, 0, 0);
        found = NSUTF8StringEncoding;
        if (n > 0) {
            said[n] = 0;
            char *number = strchr(said, ';');
            if (number) *number++ = 0;
            CFStringEncoding cf = number && *number ? (CFStringEncoding)strtoul(number, NULL, 10) : CFStringConvertIANACharSetNameToEncoding(CFS(@(said)));
            if (CFStringGetNameOfEncoding(cf)) found = CFStringConvertEncodingToNSStringEncoding(cf);
        }
    }
    self = [self initWithData:data encoding:found];
    if (self) {
        if (enc) *enc = mark == 2 ? NSUTF16StringEncoding : mark == 4 ? NSUTF32StringEncoding : found;
    } else if (error) {
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownStringEncodingError userInfo:@{NSFilePathErrorKey : path}];
    }
    return self;
}
+ (instancetype)stringWithContentsOfURL:(NSURL *)url usedEncoding:(NSStringEncoding *)enc error:(NSError **)error {
    return [[self alloc] initWithContentsOfURL:url usedEncoding:enc error:error];
}
- (instancetype)initWithContentsOfURL:(NSURL *)url usedEncoding:(NSStringEncoding *)enc error:(NSError **)error {
    if (url.isFileURL) return [self initWithContentsOfFile:url.path usedEncoding:enc error:error];
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:error];
    NSString *text = nil;
    NSStringEncoding found = data ? [NSString stringEncodingForData:data encodingOptions:nil convertedString:&text usedLossyConversion:NULL] : 0;
    if (enc && text) *enc = found;
    if (data && !text && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownStringEncodingError userInfo:@{NSURLErrorKey : url}];
    return text ? [self initWithString:text] : nil;
}

/* A byte order mark or valid UTF-8 decides. Otherwise each candidate that can
 * read all of the data is judged by how much the result looks like writing;
 * the encodings suggested come first when others look as good. */
+ (NSStringEncoding)stringEncodingForData:(NSData *)data encodingOptions:(NSDictionary<NSString *, id> *)opts
                          convertedString:(NSString **)string usedLossyConversion:(BOOL *)lossy {
    if (string) *string = nil;
    if (lossy) *lossy = NO;
    if (!data) return 0;
    NSArray<NSNumber *> *suggested = opts[NSStringEncodingDetectionSuggestedEncodingsKey] ?: @[];
    NSArray<NSNumber *> *disallowed = opts[NSStringEncodingDetectionDisallowedEncodingsKey] ?: @[];
    BOOL only = [opts[NSStringEncodingDetectionUseOnlySuggestedEncodingsKey] boolValue] && suggested.count;
    BOOL windows = [opts[NSStringEncodingDetectionFromWindowsKey] boolValue];
    id allow = opts[NSStringEncodingDetectionAllowLossyKey];
    BOOL may_lose = allow ? [allow boolValue] : YES;
    BOOL (^allowed)(NSStringEncoding) = ^BOOL(NSStringEncoding e) {
        return ![disallowed containsObject:@(e)] && (!only || [suggested containsObject:@(e)]);
    };
    NSUInteger mark;
    NSStringEncoding found = byte_order_mark(data.bytes, data.length, &mark);
    if (mark == 2 && allowed(NSUTF16StringEncoding)) found = NSUTF16StringEncoding;
    if (mark == 4 && allowed(NSUTF32StringEncoding)) found = NSUTF32StringEncoding;
    NSString *text = mark && allowed(found) ? decoded(data, found) : nil;
    if (!text) {
        found = looks_like_utf16(data, NO) ? NSUTF16LittleEndianStringEncoding : looks_like_utf16(data, YES) ? NSUTF16BigEndianStringEncoding : 0;
        text = found && allowed(found) ? decoded(data, found) : nil;
    }
    if (!text) {
        /* seven-bit text that switches sets with escape codes */
        NSData *escape = [NSData dataWithBytes:"\x1b$" length:2];
        if ([data rangeOfData:escape options:0 range:NSMakeRange(0, data.length)].length && allowed(NSISO2022JPStringEncoding))
            text = decoded(data, found = NSISO2022JPStringEncoding);
    }
    if (!text && allowed(NSUTF8StringEncoding)) text = decoded(data, found = NSUTF8StringEncoding);
    if (!text) {
        NSMutableArray<NSNumber *> *candidates = [suggested mutableCopy];
        if (!only) {
            const NSStringEncoding cp1252 = NSWindowsCP1252StringEncoding, gb = 0x80000632, big5 = 0x80000a03, euc_kr = 0x80000940, koi8 = 0x80000a02;
            const NSStringEncoding usual[] = {cp1252, NSMacOSRomanStringEncoding, NSShiftJISStringEncoding, NSJapaneseEUCStringEncoding, gb, big5, euc_kr,
                                              NSWindowsCP1251StringEncoding, koi8, NSWindowsCP1250StringEncoding, NSWindowsCP1253StringEncoding,
                                              NSWindowsCP1254StringEncoding, 0x80000505, 0x80000506};
            for (size_t i = 0; i < sizeof usual / sizeof *usual; i++)
                if (![candidates containsObject:@(usual[i])] && !(windows && (usual[i] == NSMacOSRomanStringEncoding || usual[i] == koi8)))
                    [candidates addObject:@(usual[i])];
        }
        double best = -1e9;
        for (NSUInteger i = 0; i < candidates.count; i++) {
            NSStringEncoding e = candidates[i].unsignedIntegerValue;
            NSString *read = allowed(e) ? decoded(data, e) : nil;
            if (!read) continue;
            double score = plausibility(read, opts[NSStringEncodingDetectionLikelyLanguageKey]) + (i < suggested.count ? .4 : 0) - .001 * (double)i;
            /* an encoding of two bytes to a character that reads everything as such is no accident */
            if (read.length < data.length) score += .25;
            if (score > best) { best = score; found = e; text = read; }
        }
        if (text && best < -1 && !only && may_lose) text = nil;
    }
    if (!text && may_lose) {
        found = 0;
        for (NSNumber *e in [suggested arrayByAddingObjectsFromArray:@[ @(NSUTF8StringEncoding), @(NSWindowsCP1252StringEncoding) ]])
            if (allowed(e.unsignedIntegerValue)) { found = e.unsignedIntegerValue; break; }
        if (found) text = decoded_lossily(data, found, opts[NSStringEncodingDetectionLossySubstitutionKey] ?: @"\ufffd");
        if (found && lossy) *lossy = YES;
    }
    if (!text) return 0;
    if (string) *string = text;
    return found;
}

/* ---- percent escapes, before the allowed characters were named ---- */

- (NSString *)stringByAddingPercentEscapesUsingEncoding:(NSStringEncoding)enc {
    return (__bridge_transfer NSString *)CFURLCreateStringByAddingPercentEscapes(NULL, CFS(self), NULL, NULL, BNCFEncoding(enc));
}
- (NSString *)stringByReplacingPercentEscapesUsingEncoding:(NSStringEncoding)enc {
    return (__bridge_transfer NSString *)CFURLCreateStringByReplacingPercentEscapesUsingEncoding(NULL, CFS(self), CFSTR(""), BNCFEncoding(enc));
}

/* ---- folding and searching ---- */

- (NSString *)stringByFoldingWithOptions:(NSStringCompareOptions)options locale:(NSLocale *)locale {
    NSString *s = (options & NSCaseInsensitiveSearch) ? [self lowercaseStringWithLocale:locale] : self;
    NSMutableString *folded = [s mutableCopy];
    CFStringFold((__bridge CFMutableStringRef)folded, options & (NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch), NULL);
    return [folded copy];
}
- (NSString *)commonPrefixWithString:(NSString *)other options:(NSStringCompareOptions)mask {
    NSUInteger n = self.length, m = other.length, i = 0, j = 0;
    mask &= NSCaseInsensitiveSearch | NSLiteralSearch | NSDiacriticInsensitiveSearch | NSWidthInsensitiveSearch;
    while (i < n && j < m) {
        NSRange a = [self rangeOfComposedCharacterSequenceAtIndex:i], b = [other rangeOfComposedCharacterSequenceAtIndex:j];
        NSString *x = [self substringWithRange:a], *y = [other substringWithRange:b];
        if ([x compare:y options:mask] != NSOrderedSame) break;
        i = NSMaxRange(a);
        j = NSMaxRange(b);
    }
    return [self substringToIndex:i];
}
- (BOOL)localizedStandardContainsString:(NSString *)str { return [self localizedStandardRangeOfString:str].location != NSNotFound; }
/* As the Finder and Spotlight search: neither case nor accents matter. */
- (NSRange)localizedStandardRangeOfString:(NSString *)str {
    return [self rangeOfString:str options:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch range:NSMakeRange(0, self.length)
                        locale:NSLocale.currentLocale];
}

/* ---- transforms ---- */

- (NSString *)stringByApplyingTransform:(NSStringTransform)transform reverse:(BOOL)reverse {
    NSMutableString *s = [self mutableCopy];
    return [s applyTransform:transform reverse:reverse range:NSMakeRange(0, s.length) updatedRange:NULL] ? [s copy] : nil;
}

/* ---- paths ---- */

- (NSArray<NSString *> *)stringsByAppendingPaths:(NSArray<NSString *> *)paths {
    NSMutableArray *all = [NSMutableArray arrayWithCapacity:paths.count];
    for (NSString *p in paths) [all addObject:[self stringByAppendingPathComponent:p]];
    return [all copy];
}
- (NSString *)stringByAppendingPathComponent:(NSString *)name conformingToType:(UTType *)type {
    return [self stringByAppendingPathComponent:with_extension(name, type)];
}
- (NSString *)stringByAppendingPathExtensionForType:(UTType *)type { return with_extension(self, type); }
/* Every path the receiver could be the start of, and how many; the output
 * name is as much of them as they share. */
- (NSUInteger)completePathIntoString:(NSString **)outputName caseSensitive:(BOOL)flag matchesIntoArray:(NSArray<NSString *> **)outputArray
                         filterTypes:(NSArray<NSString *> *)filterTypes {
    if (outputName) *outputName = nil;
    if (outputArray) *outputArray = nil;
    NSString *path = self.stringByExpandingTildeInPath;
    BOOL in_folder = [path hasSuffix:@"/"];
    NSString *folder = in_folder ? path : path.stringByDeletingLastPathComponent, *start = in_folder ? @"" : path.lastPathComponent;
    if (!path.length) return 0;
    NSStringCompareOptions how = NSAnchoredSearch | (flag ? 0 : NSCaseInsensitiveSearch);
    NSMutableArray *matches = [NSMutableArray array];
    for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder.length ? folder : @"." error:NULL]) {
        if (start.length ? [name rangeOfString:start options:how].location != 0 : [name hasPrefix:@"."]) continue;
        if (filterTypes.count) {
            BOOL wanted = NO;
            for (NSString *type in filterTypes) wanted |= [name.pathExtension caseInsensitiveCompare:type] == NSOrderedSame;
            if (!wanted) continue;
        }
        [matches addObject:[folder stringByAppendingPathComponent:name]];
    }
    [matches sortUsingSelector:@selector(compare:)];
    if (matches.count && outputName) {
        NSString *common = matches[0];
        for (NSString *m in matches) common = [common commonPrefixWithString:m options:flag ? 0 : NSCaseInsensitiveSearch];
        BOOL folder_itself = NO;
        if (matches.count == 1 && [[NSFileManager defaultManager] fileExistsAtPath:common isDirectory:&folder_itself] && folder_itself)
            common = [common stringByAppendingString:@"/"];
        *outputName = [self hasPrefix:@"~"] ? common.stringByAbbreviatingWithTildeInPath : common;
    }
    if (matches.count && outputArray) *outputArray = [matches copy];
    return matches.count;
}

/* ---- property lists ---- */

- (id)propertyList {
    if (!self.length) return nil;
    NSError *error = nil;
    id list = [NSPropertyListSerialization propertyListWithData:[self dataUsingEncoding:NSUTF8StringEncoding] options:NSPropertyListImmutable
                                                         format:NULL error:&error];
    if (!list) {
        NSString *why = error.userInfo[NSDebugDescriptionErrorKey] ?: error.localizedDescription;
        BNRaise("NSParseErrorException", "-[NSString propertyList]: %s", why.UTF8String);
    }
    return list;
}
- (NSDictionary *)propertyListFromStringsFileFormat {
    id list = self.propertyList;
    return [list isKindOfClass:[NSDictionary class]] ? list : nil;
}
/* A string has variants only when a strings dictionary gave it some, which
 * are not kept here. */
- (NSString *)variantFittingPresentationWidth:(NSInteger)width { return self; }

/* ---- formats from elsewhere, checked against what the caller will pass ---- */

+ (instancetype)stringWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid error:(NSError **)error, ... {
    va_list args;
    va_start(args, error);
    id s = with_format([self alloc], format, valid, nil, args, error);
    va_end(args);
    return s;
}
+ (instancetype)localizedStringWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid error:(NSError **)error, ... {
    va_list args;
    va_start(args, error);
    id s = with_format([self alloc], format, valid, NSLocale.currentLocale, args, error);
    va_end(args);
    return s;
}
- (instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid error:(NSError **)error, ... {
    va_list args;
    va_start(args, error);
    self = with_format(self, format, valid, nil, args, error);
    va_end(args);
    return self;
}
- (instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid locale:(id)locale error:(NSError **)error, ... {
    va_list args;
    va_start(args, error);
    self = with_format(self, format, valid, locale, args, error);
    va_end(args);
    return self;
}
- (instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid arguments:(va_list)args error:(NSError **)error {
    return with_format(self, format, valid, nil, args, error);
}
- (instancetype)initWithValidatedFormat:(NSString *)format validFormatSpecifiers:(NSString *)valid locale:(id)locale arguments:(va_list)args
                                  error:(NSError **)error {
    return with_format(self, format, valid, locale, args, error);
}
@end

@implementation NSMutableString (NSStringTransforms)
- (BOOL)applyTransform:(NSStringTransform)transform reverse:(BOOL)reverse range:(NSRange)range updatedRange:(NSRange *)resultingRange {
    if (range.location > self.length || range.length > self.length - range.location)
        BNRaise("NSRangeException", "-[NSMutableString applyTransform:reverse:range:updatedRange:]: range {%lu, %lu} out of bounds; string length %lu",
                (unsigned long)range.location, (unsigned long)range.length, (unsigned long)self.length);
    NSMutableString *part = [[self substringWithRange:range] mutableCopy];
    if (!CFStringTransform((__bridge CFMutableStringRef)part, NULL, CFS(transform), reverse)) return NO;
    [self replaceCharactersInRange:range withString:part];
    if (resultingRange) *resultingRange = NSMakeRange(range.location, part.length);
    return YES;
}
@end
