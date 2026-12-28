/* Older Foundation methods that programs still send: string comparison and
 * search over a range, canonical composition, whole-array sorting by
 * selector, UUID bytes, time zone names and file-reference URLs. */
#import "FoundationInternal.h"

char *_bn_normalize(const char *s, int form);
static NSString *normalized(NSString *s, int form) {
    const char *utf8 = s.UTF8String;
    char *n = utf8 ? _bn_normalize(utf8, form) : NULL;
    NSString *out = n ? @(n) : nil;
    free(n);
    return out ?: [s copy];
}
@implementation NSString (BittenClassic)
- (NSString *)precomposedStringWithCanonicalMapping { return normalized(self, 0); }
- (NSString *)decomposedStringWithCanonicalMapping { return normalized(self, 1); }
- (NSString *)precomposedStringWithCompatibilityMapping { return normalized(self, 2); }
- (NSString *)decomposedStringWithCompatibilityMapping { return normalized(self, 3); }
- (NSComparisonResult)compare:(NSString *)other options:(NSStringCompareOptions)options range:(NSRange)range {
    return [[self substringWithRange:range] compare:other options:options];
}
- (NSComparisonResult)compare:(NSString *)other options:(NSStringCompareOptions)options range:(NSRange)range locale:(id)locale {
    return [self compare:other options:options range:range];
}
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set options:(NSStringCompareOptions)options {
    return [self rangeOfCharacterFromSet:set options:options range:NSMakeRange(0, self.length)];
}
- (NSRange)rangeOfCharacterFromSet:(NSCharacterSet *)set options:(NSStringCompareOptions)options range:(NSRange)range {
    if (NSMaxRange(range) > self.length)
        [NSException raise:NSRangeException format:@"-[NSString rangeOfCharacterFromSet:options:range:]: range %@ out of bounds; string length %lu",
                                                   NSStringFromRange(range), (unsigned long)self.length];
    BOOL backwards = (options & NSBackwardsSearch) != 0, anchored = (options & NSAnchoredSearch) != 0;
    for (NSUInteger i = 0; i < range.length; i++) {
        NSUInteger at = backwards ? NSMaxRange(range) - 1 - i : range.location + i;
        if ([set characterIsMember:[self characterAtIndex:at]]) return NSMakeRange(at, 1);
        if (anchored) break;
    }
    return NSMakeRange(NSNotFound, 0);
}
- (NSString *)stringByReplacingOccurrencesOfString:(NSString *)target withString:(NSString *)replacement
                                           options:(NSStringCompareOptions)options range:(NSRange)range {
    NSMutableString *out = [self mutableCopy];
    [out replaceOccurrencesOfString:target withString:replacement options:options range:range];
    return [out copy];
}
- (NSString *)lowercaseStringWithLocale:(NSLocale *)locale { return self.lowercaseString; }
- (NSString *)uppercaseStringWithLocale:(NSLocale *)locale { return self.uppercaseString; }
- (NSString *)capitalizedStringWithLocale:(NSLocale *)locale { return self.capitalizedString; }
- (NSString *)localizedCapitalizedString { return self.capitalizedString; }
- (instancetype)initWithBytesNoCopy:(void *)bytes length:(NSUInteger)length encoding:(NSStringEncoding)encoding
                       freeWhenDone:(BOOL)freeWhenDone {
    self = [self initWithBytes:bytes length:length encoding:encoding];
    if (self && freeWhenDone) free(bytes);
    return self;
}
@end

@implementation NSMutableArray (BittenClassic)
- (void)sortUsingSelector:(SEL)comparator {
    [self sortUsingComparator:^NSComparisonResult(id a, id b) {
        return ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(a, comparator, b);
    }];
}
- (void)removeObjectsInRange:(NSRange)range {
    if (NSMaxRange(range) > self.count)
        [NSException raise:NSRangeException format:@"-[NSMutableArray removeObjectsInRange:]: range %@ extends beyond bounds [0 .. %ld]",
                                                   NSStringFromRange(range), (long)self.count - 1];
    for (NSUInteger i = range.length; i--;) [self removeObjectAtIndex:range.location + i];
}
@end

@implementation NSIndexSet (BittenClassic)
- (NSUInteger)getIndexes:(NSUInteger *)buffer maxCount:(NSUInteger)max inIndexRange:(NSRange *)range {
    NSUInteger from = range ? range->location : 0, end = range ? NSMaxRange(*range) : NSNotFound, n = 0;
    NSUInteger at = [self containsIndex:from] ? from : [self indexGreaterThanIndex:from];
    for (; n < max && at != NSNotFound && at < end; at = [self indexGreaterThanIndex:at]) buffer[n++] = at;
    if (range) {
        NSUInteger next = n ? buffer[n - 1] + 1 : end;
        if (at == NSNotFound || at >= end) next = end;
        *range = NSMakeRange(next, end - next);
    }
    return n;
}
@end

@implementation NSObject (BittenClassicKVC)
- (NSDictionary<NSString *, id> *)dictionaryWithValuesForKeys:(NSArray<NSString *> *)keys {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *key in keys) values[key] = [self valueForKey:key] ?: [NSNull null];
    return values;
}
- (void)setValuesForKeysWithDictionary:(NSDictionary<NSString *, id> *)values {
    for (NSString *key in values) [self setValue:values[key] == [NSNull null] ? nil : values[key] forKey:key];
}
@end

@implementation NSURL (BittenClassic)
/* File-reference URLs (file:///.file/id=...) are never made here. */
- (BOOL)isFileReferenceURL { return NO; }
- (NSURL *)filePathURL { return self.isFileURL ? self : nil; }
- (NSURL *)fileReferenceURL { return self.isFileURL && [self checkResourceIsReachableAndReturnError:NULL] ? self : nil; }
@end

/* -performSelector:target:argument:order:modes: messages are the target's
 * to cancel here, as delayed ones are. */
@implementation NSRunLoop (BittenCancel)
- (void)cancelPerformSelectorsWithTarget:(id)target { [NSObject cancelPreviousPerformRequestsWithTarget:target]; }
@end

extern CFStringRef CFLocaleCreateCanonicalLanguageIdentifierFromString(CFAllocatorRef allocator, CFStringRef string);
@implementation NSLocale (BittenCanonical)
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string {
    return (__bridge_transfer NSString *)CFLocaleCreateCanonicalLanguageIdentifierFromString(NULL, (__bridge CFStringRef)string);
}
@end
extern void *malloc_default_zone(void);
void *NSDefaultMallocZone(void) { return malloc_default_zone(); }

@implementation NSValue (BittenClassic)
+ (NSValue *)value:(const void *)value withObjCType:(const char *)type { return [self valueWithBytes:value objCType:type]; }
@end
@implementation NSString (BittenOlder)
- (NSStringEncoding)fastestEncoding { return NSUTF16StringEncoding; }
- (NSString *)localizedLowercaseString { return [self lowercaseStringWithLocale:NSLocale.currentLocale]; }
- (NSString *)localizedUppercaseString { return [self uppercaseStringWithLocale:NSLocale.currentLocale]; }
@end
@implementation NSPropertyListSerialization (BittenClassic)
+ (id)propertyListFromData:(NSData *)data mutabilityOption:(NSPropertyListMutabilityOptions)options
                    format:(NSPropertyListFormat *)format errorDescription:(NSString **)description {
    __autoreleasing NSError *error = nil;
    id list = data ? [self propertyListWithData:data options:options format:format error:&error] : nil;
    if (description) *description = list ? nil : error.localizedDescription ?: @"no data";
    return list;
}
@end
@implementation NSFileManager (BittenClassic)
- (BOOL)changeFileAttributes:(NSDictionary *)attributes atPath:(NSString *)path {
    return [self setAttributes:attributes ofItemAtPath:path error:NULL];
}
@end
