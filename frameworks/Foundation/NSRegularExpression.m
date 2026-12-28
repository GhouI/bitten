/* NSRegularExpression.
 *
 * The patterns are ICU's syntax (as documented for NSRegularExpression),
 * matched by a backtracking engine over UTF-16 (NSRegularExpressionParser.m
 * compiles a pattern, NSRegularExpressionMatcher.m runs it):
 *   literals and escapes (\t \n \r \f \a \e \0oo \xhh \x{h..} \uhhhh \Uhhhhhhhh \cX \Q..\E),
 *   . [...] (ranges, negation, nested sets, [:posix:], \d \w \s \h \p{..} inside),
 *   \d \D \w \W \s \S \h \H \R \p{..} \P{..},
 *   ^ $ \A \z \Z \b \B \G,
 *   groups ( ), (?: ), (?<name> ), (?P<name> ), (?'name' ), (?> ), (?= ), (?! ), (?<= ), (?<! ),
 *   inline flags (?imsx-imsx) and (?imsx-imsx: ),
 *   * + ? {n} {n,} {n,m}, lazy (?) and possessive (+) forms,
 *   back references \1.. and \k<name>, and the NSRegularExpression options.
 * Unicode categories follow the same approximations as NSCharacterSet.m.
 * A match that backtracks past a step budget fails, as ICU's time limit
 * would stop it. */
#import "NSRegularExpressionInternal.h"
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

@implementation NSRegularExpression {
    NSString *_pattern;
    NSRegularExpressionOptions _options;
    BNRegexProgram *_prog;
}
+ (instancetype)regularExpressionWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error {
    return [[self alloc] initWithPattern:pattern options:options error:error];
}
- (instancetype)initWithPattern:(NSString *)pattern options:(NSRegularExpressionOptions)options error:(NSError **)error {
    if (!(self = [super init])) return nil;
    if (!pattern) pattern = @"";
    NSString *why = nil;
    _prog = BNRegexCompile(pattern, options, &why);
    if (!_prog) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:2048
                                     userInfo:@{@"NSInvalidValue" : pattern,
                                                NSLocalizedDescriptionKey : [NSString stringWithFormat:
                                                    @"The value “%@” is invalid.", pattern],
                                                @"NSDebugDescription" : why ?: @"invalid pattern"}];
        return nil;
    }
    _pattern = [pattern copy];
    _options = options;
    return self;
}
- (instancetype)init { return [self initWithPattern:@"" options:0 error:NULL]; }
- (void)dealloc { BNRegexFree(_prog); }
- (NSString *)pattern { return _pattern; }
- (NSRegularExpressionOptions)options { return _options; }
- (NSUInteger)numberOfCaptureGroups { return (NSUInteger)_prog->ngroups; }
- (NSInteger)_bn_groupNamed:(NSString *)name {
    NSUInteger i = name.length ? [_prog->names indexOfObject:name] : NSNotFound;
    return i == NSNotFound ? -1 : (NSInteger)i + 1;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)other {
    return [other isKindOfClass:[NSRegularExpression class]] && [((NSRegularExpression *)other)->_pattern isEqual:_pattern] &&
           ((NSRegularExpression *)other)->_options == _options;
}
- (NSUInteger)hash { return _pattern.hash ^ _options; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p> %@ 0x%lx", NSStringFromClass([self class]), (void *)self, _pattern, (unsigned long)_options];
}

+ (NSString *)escapedPatternForString:(NSString *)string {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < string.length; i++) {
        unichar c = [string characterAtIndex:i];
        if (c < 0x80 && strchr("*?+[(){}^$|\\./", c) && c) [out appendString:@"\\"];
        [out appendFormat:@"%C", c];
    }
    return out;
}
+ (NSString *)escapedTemplateForString:(NSString *)string {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < string.length; i++) {
        unichar c = [string characterAtIndex:i];
        if (c == '$' || c == '\\') [out appendString:@"\\"];
        [out appendFormat:@"%C", c];
    }
    return out;
}

/* The engine runs over the whole string; ranges outside the search range
 * are invisible, as with ICU's default (non-transparent, anchoring) bounds. */
- (void)enumerateMatchesInString:(NSString *)string
                         options:(NSMatchingOptions)options
                           range:(NSRange)range
                      usingBlock:(void (^)(NSTextCheckingResult *_Nullable, NSMatchingFlags, BOOL *))block {
    if (!string) [NSException raise:NSInvalidArgumentException format:@"-[NSRegularExpression enumerateMatchesInString:...]: nil string"];
    if (NSMaxRange(range) > string.length)
        [NSException raise:NSRangeException format:@"-[NSRegularExpression enumerateMatchesInString:...]: range out of bounds"];
    NSUInteger len = range.length;
    unichar *buf = malloc((len + 1) * sizeof(unichar));
    [string getCharacters:buf range:range];
    int ng = _prog->ngroups;
    NSRange *ranges = malloc((size_t)(ng + 1) * sizeof(NSRange));
    BOOL stop = NO;
    int pos = 0, timed_out = 0;
    int anchored = (options & NSMatchingAnchored) != 0;
    while (pos <= (int)len && !stop) {
        if (!BNRegexSearch(_prog, buf, (int)len, pos, anchored, ranges, &timed_out)) break;
        for (int g = 0; g <= ng; g++)
            if (ranges[g].location != NSNotFound) ranges[g].location += range.location;
        NSTextCheckingResult *r = [NSTextCheckingResult regularExpressionCheckingResultWithRanges:ranges
                                                                                            count:(NSUInteger)ng + 1
                                                                                regularExpression:self];
        block(r, 0, &stop);
        int end = (int)(ranges[0].location - range.location + ranges[0].length);
        if (ranges[0].length == 0) {
            if (end >= (int)len) break;
            int l = 1;
            if (buf[end] >= 0xd800 && buf[end] < 0xdc00 && end + 1 < (int)len) l = 2;
            pos = end + l;
        } else {
            pos = end;
        }
        if (anchored) break; /* NSMatchingAnchored: matches must start where the last ended */
    }
    free(ranges);
    free(buf);
    if ((options & NSMatchingReportCompletion) && !stop)
        block(nil, NSMatchingCompleted | (timed_out ? NSMatchingInternalError : 0), &stop);
}

- (NSArray<NSTextCheckingResult *> *)matchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    NSMutableArray *out = [NSMutableArray array];
    [self enumerateMatchesInString:string options:options & ~NSMatchingReportCompletion range:range
                        usingBlock:^(NSTextCheckingResult *r, NSMatchingFlags f, BOOL *stop) { if (r) [out addObject:r]; }];
    return out;
}
- (NSUInteger)numberOfMatchesInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    __block NSUInteger n = 0;
    [self enumerateMatchesInString:string options:options & ~NSMatchingReportCompletion range:range
                        usingBlock:^(NSTextCheckingResult *r, NSMatchingFlags f, BOOL *stop) { if (r) n++; }];
    return n;
}
- (NSTextCheckingResult *)firstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    __block NSTextCheckingResult *first = nil;
    [self enumerateMatchesInString:string options:options & ~NSMatchingReportCompletion range:range
                        usingBlock:^(NSTextCheckingResult *r, NSMatchingFlags f, BOOL *stop) {
                            if (r) { first = r; *stop = YES; }
                        }];
    return first;
}
- (NSRange)rangeOfFirstMatchInString:(NSString *)string options:(NSMatchingOptions)options range:(NSRange)range {
    NSTextCheckingResult *r = [self firstMatchInString:string options:options range:range];
    return r ? r.range : NSMakeRange(NSNotFound, 0);
}

- (NSString *)replacementStringForResult:(NSTextCheckingResult *)result
                                inString:(NSString *)string
                                  offset:(NSInteger)offset
                                template:(NSString *)templ {
    NSMutableString *out = [NSMutableString string];
    NSUInteger n = templ.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [templ characterAtIndex:i];
        if (c == '\\' && i + 1 < n) {
            [out appendFormat:@"%C", [templ characterAtIndex:++i]];
            continue;
        }
        if (c == '$' && i + 1 < n) {
            unichar d = [templ characterAtIndex:i + 1];
            NSInteger g = -1;
            NSUInteger j = i + 1;
            if (d >= '0' && d <= '9') {
                g = d - '0';
                j = i + 2;
                /* more digits while the group exists */
                while (j < n) {
                    unichar e = [templ characterAtIndex:j];
                    if (e < '0' || e > '9' || g * 10 + (e - '0') > (NSInteger)result.numberOfRanges - 1) break;
                    g = g * 10 + (e - '0');
                    j++;
                }
            } else if (d == '{') {
                NSUInteger close = j + 1;
                while (close < n && [templ characterAtIndex:close] != '}') close++;
                if (close < n) {
                    NSString *name = [templ substringWithRange:NSMakeRange(j + 1, close - j - 1)];
                    g = [self _bn_groupNamed:name];
                    j = close + 1;
                }
            }
            if (g >= 0) {
                if ((NSUInteger)g < result.numberOfRanges) {
                    NSRange r = [result rangeAtIndex:(NSUInteger)g];
                    if (r.location != NSNotFound) {
                        r.location = (NSUInteger)((NSInteger)r.location + offset);
                        [out appendString:[string substringWithRange:r]];
                    }
                }
                i = j - 1;
                continue;
            }
        }
        [out appendFormat:@"%C", c];
    }
    return out;
}

- (NSString *)stringByReplacingMatchesInString:(NSString *)string
                                       options:(NSMatchingOptions)options
                                         range:(NSRange)range
                                  withTemplate:(NSString *)templ {
    NSArray<NSTextCheckingResult *> *matches = [self matchesInString:string options:options range:range];
    if (!matches.count) return [string copy];
    NSMutableString *out = [NSMutableString string];
    NSUInteger last = 0;
    for (NSTextCheckingResult *m in matches) {
        NSRange r = m.range;
        [out appendString:[string substringWithRange:NSMakeRange(last, r.location - last)]];
        [out appendString:[self replacementStringForResult:m inString:string offset:0 template:templ]];
        last = NSMaxRange(r);
    }
    [out appendString:[string substringFromIndex:last]];
    return out;
}
- (NSUInteger)replaceMatchesInString:(NSMutableString *)string
                             options:(NSMatchingOptions)options
                               range:(NSRange)range
                        withTemplate:(NSString *)templ {
    NSArray<NSTextCheckingResult *> *matches = [self matchesInString:string options:options range:range];
    NSString *original = [string copy];
    for (NSTextCheckingResult *m in matches.reverseObjectEnumerator)
        [string replaceCharactersInRange:m.range withString:[self replacementStringForResult:m inString:original offset:0 template:templ]];
    return matches.count;
}
@end
