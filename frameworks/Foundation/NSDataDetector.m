/* NSDataDetector: links, mail addresses and phone numbers, by regular
 * expressions, and dates in English (NSDateReading.m). */
#import "FoundationInternal.h"

@implementation NSDataDetector {
    NSTextCheckingTypes _types;
    NSRegularExpression *_links, *_emails, *_phones;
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
    return self;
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
