/* NSDataDetector: links, mail addresses, phone numbers, postal addresses
 * and flights, by regular expressions, and dates in English
 * (NSDateReading.m). A street address counts only with its town and a state
 * or postal code that could be American, Canadian or British. */
#import "FoundationInternal.h"

@implementation NSDataDetector {
    NSTextCheckingTypes _types;
    NSRegularExpression *_links, *_emails, *_phones, *_addresses, *_flights;
}
#define STREET                                                                                                              \
    @"(\\d{1,6}[A-Za-z]?(?:[ \\t]+[NSEW]\\.?)?(?:[ \\t]+[\\p{Lu}\\d][\\p{L}\\d'.-]*){1,4}?[ \\t]+"                                      \
    @"(?:Street|St|Avenue|Ave|Road|Rd|Boulevard|Blvd|Lane|Ln|Drive|Dr|Court|Ct|Place|Pl|Square|Sq|Way|Parkway|Pkwy|"       \
    @"Terrace|Highway|Hwy|Circle|Cir|Loop|Close|Crescent|Gardens|Row|Broadway)\\b\\.?(?:[ \\t]+(?:NE|NW|SE|SW|[NSEW])\\b)?"    \
    @"(?:,?[ \\t]+(?:Suite|Ste|Apt|Unit|Floor)\\.?[ \\t]*[\\w-]+|,?[ \\t]+#[ \\t]*[\\w-]+)?)"
#define TOWN @"(\\p{Lu}[\\p{L}'.-]*(?:[ \\t]\\p{Lu}[\\p{L}'.-]*){0,3}?)"
#define STATES                                                                                                              \
    @"A[KLRZ]|C[AOT]|D[CE]|FL|GA|HI|I[ADLN]|K[SY]|LA|M[ADEINOST]|N[CDEHJMVY]|O[HKR]|PA|RI|S[CD]|T[NX]|UT|V[AT]|W[AIVY]|"   \
    @"AB|BC|MB|N[BLSTU]|ON|PE|QC|SK|YT"
#define COUNTRY @"(?:[,\\s]\\s*(USA|U\\.S\\.A\\.|United States(?: of America)?|Canada|United Kingdom|UK|England|Scotland|Wales)\\b)?"

/* The names airlines' codes stand for, both of which a flight is written
 * with. */
static NSDictionary<NSString *, NSString *> *airlines(void) {
    static NSDictionary *names;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        names = @{@"AA" : @"American Airlines", @"AC" : @"Air Canada", @"AF" : @"Air France", @"AS" : @"Alaska Airlines",
                  @"BA" : @"British Airways", @"B6" : @"JetBlue", @"CX" : @"Cathay Pacific", @"DL" : @"Delta", @"EK" : @"Emirates",
                  @"FR" : @"Ryanair", @"IB" : @"Iberia", @"JL" : @"Japan Airlines", @"KL" : @"KLM", @"LH" : @"Lufthansa",
                  @"LX" : @"Swiss", @"NH" : @"All Nippon Airways", @"QF" : @"Qantas", @"QR" : @"Qatar Airways",
                  @"SQ" : @"Singapore Airlines", @"TK" : @"Turkish Airlines", @"UA" : @"United", @"U2" : @"easyJet",
                  @"VS" : @"Virgin Atlantic", @"WN" : @"Southwest"};
    });
    return names;
}
+ (instancetype)dataDetectorWithTypes:(NSTextCheckingTypes)types error:(NSError **)error {
    return [[self alloc] initWithTypes:types error:error];
}
- (instancetype)initWithTypes:(NSTextCheckingTypes)types error:(NSError **)error {
    NSTextCheckingTypes supported = NSTextCheckingTypeLink | NSTextCheckingTypePhoneNumber | NSTextCheckingTypeDate |
                                    NSTextCheckingTypeAddress | NSTextCheckingTypeTransitInformation;
    if (!types || (types & ~supported)) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:2048 userInfo:nil];
        return nil;
    }
    if (!(self = [super initWithPattern:@"" options:0 error:error])) return nil;
    _types = types;
    if (types & NSTextCheckingTypeLink) {
        _links = [[NSRegularExpression alloc]
            initWithPattern:@"(?i)\\b(?:(?:[a-z][a-z0-9+.-]*)://[^\\s<>\"]+|www\\.[a-z0-9-]+(?:\\.[a-z0-9-]+)+[^\\s<>\"]*|"
                            @"(?:mailto|tel|sms|facetime):[^\\s<>\"]+)"
                    options:0 error:NULL];
        _emails = [[NSRegularExpression alloc]
            initWithPattern:@"(?i)\\b[a-z0-9._%+-]+@[a-z0-9-]+(?:\\.[a-z0-9-]+)*\\.[a-z]{2,}\\b" options:0 error:NULL];
    }
    if (types & NSTextCheckingTypePhoneNumber)
        _phones = [[NSRegularExpression alloc]
            initWithPattern:@"(?<![\\w+])(?:\\+\\d{1,3}[ .-]?)?(?:\\(\\d{2,4}\\)[ .-]?|\\d{2,4}[ .-])\\d{3,4}[ .-]?\\d{3,4}(?!\\w)"
                    options:0 error:NULL];
    if (types & NSTextCheckingTypeAddress)
        _addresses = [[NSRegularExpression alloc]
            initWithPattern:@"(?<![\\w.])" STREET @"[ \\t]*[,\\n]\\s*" TOWN @"(?:[,\\s]\\s*(" STATES @")\\b(?:\\s+(\\d{5}(?:-\\d{4})?|"
                            @"[A-Z]\\d[A-Z] ?\\d[A-Z]\\d)\\b)?|[,\\s]\\s*([A-Z]{1,2}\\d[A-Z\\d]? ?\\d[A-Z]{2})\\b)" COUNTRY
                    options:0 error:NULL];
    if (types & NSTextCheckingTypeTransitInformation) {
        NSArray *names = [[airlines().allValues sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator allObjects];
        _flights = [[NSRegularExpression alloc]
            initWithPattern:[NSString stringWithFormat:@"\\b(?:(%@)(?: Airlines| Air Lines)?(?: [Ff]light)?(?: #| )|(?:[Ff]light )?(%@) ?)(\\d{1,4})\\b",
                                      [names componentsJoinedByString:@"|"], [airlines().allKeys componentsJoinedByString:@"|"]]
                    options:0 error:NULL];
    }
    return self;
}
static NSString *part(NSString *string, NSTextCheckingResult *m, NSUInteger group) {
    NSRange r = [m rangeAtIndex:group];
    return r.location == NSNotFound || !r.length ? nil : [string substringWithRange:r];
}
- (NSTextCheckingTypes)checkingTypes { return _types; }

static NSRange trim_link(NSString *s, NSRange r) {
    /* trailing punctuation that ends a sentence is not part of a link */
    while (r.length) {
        unichar c = [s characterAtIndex:NSMaxRange(r) - 1];
        if (c == '.' || c == ',' || c == ';' || c == ':' || c == '!' || c == '?' || c == '\'' || c == '"') r.length--;
        else if (c == ')') {
            NSString *sub = [s substringWithRange:r];
            NSUInteger open = [[sub componentsSeparatedByString:@"("] count], close = [[sub componentsSeparatedByString:@")"] count];
            if (close > open) r.length--;
            else break;
        } else break;
    }
    return r;
}

- (void)enumerateMatchesInString:(NSString *)string
                         options:(NSMatchingOptions)options
                           range:(NSRange)range
                      usingBlock:(void (^)(NSTextCheckingResult *_Nullable, NSMatchingFlags, BOOL *))block {
    NSMutableArray<NSTextCheckingResult *> *found = [NSMutableArray array];
    for (NSTextCheckingResult *m in [_links matchesInString:string options:0 range:range]) {
        NSRange r = trim_link(string, m.range);
        if (!r.length) continue;
        NSString *text = [string substringWithRange:r];
        if ([text.lowercaseString hasPrefix:@"www."]) text = [@"http://" stringByAppendingString:text];
        NSURL *url = [NSURL URLWithString:text];
        if (url) [found addObject:[NSTextCheckingResult linkCheckingResultWithRange:r URL:url]];
    }
    for (NSTextCheckingResult *m in [_emails matchesInString:string options:0 range:range]) {
        NSURL *url = [NSURL URLWithString:[@"mailto:" stringByAppendingString:[string substringWithRange:m.range]]];
        if (url) [found addObject:[NSTextCheckingResult linkCheckingResultWithRange:m.range URL:url]];
    }
    for (NSTextCheckingResult *m in [_phones matchesInString:string options:0 range:range])
        [found addObject:[NSTextCheckingResult phoneNumberCheckingResultWithRange:m.range
                                                                      phoneNumber:[string substringWithRange:m.range]]];
    for (NSTextCheckingResult *m in [_addresses matchesInString:string options:0 range:range]) {
        NSMutableDictionary *parts = [NSMutableDictionary dictionary];
        parts[NSTextCheckingStreetKey] = part(string, m, 1);
        parts[NSTextCheckingCityKey] = part(string, m, 2);
        parts[NSTextCheckingStateKey] = part(string, m, 3);
        parts[NSTextCheckingZIPKey] = part(string, m, 4) ?: part(string, m, 5);
        parts[NSTextCheckingCountryKey] = part(string, m, 6);
        [found addObject:[NSTextCheckingResult addressCheckingResultWithRange:m.range components:parts]];
    }
    for (NSTextCheckingResult *m in [_flights matchesInString:string options:0 range:range]) {
        NSString *code = part(string, m, 2);
        [found addObject:[NSTextCheckingResult
                             transitInformationCheckingResultWithRange:m.range
                                                            components:@{NSTextCheckingAirlineKey : part(string, m, 1) ?: airlines()[code],
                                                                         NSTextCheckingFlightKey : part(string, m, 3)}]];
    }
    if (_types & NSTextCheckingTypeDate) {
        NSRange rest = range, r;
        NSDate *date;
        while ((date = BNFindDate(string, rest, &r))) {
            [found addObject:[NSTextCheckingResult dateCheckingResultWithRange:r date:date]];
            rest = NSMakeRange(NSMaxRange(r), NSMaxRange(range) - NSMaxRange(r));
        }
    }
    [found sortUsingComparator:^NSComparisonResult(NSTextCheckingResult *a, NSTextCheckingResult *b) {
        if (a.range.location != b.range.location) return a.range.location < b.range.location ? NSOrderedAscending : NSOrderedDescending;
        return a.range.length > b.range.length ? NSOrderedAscending : a.range.length < b.range.length ? NSOrderedDescending : NSOrderedSame;
    }];
    BOOL stop = NO;
    NSUInteger covered = 0;
    for (NSTextCheckingResult *r in found) {
        if (r.range.location < covered) continue; /* overlaps an earlier result */
        covered = NSMaxRange(r.range);
        block(r, 0, &stop);
        if (stop) return;
    }
    if (options & NSMatchingReportCompletion) block(nil, NSMatchingCompleted, &stop);
}
@end
