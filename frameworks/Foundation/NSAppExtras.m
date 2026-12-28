/* Smaller methods native Cocoa applications send: comparisons for display,
 * index set ranges, searching parts of arrays, paths and URLs. */
#import <Foundation/Foundation.h>
#include <pwd.h>
#include <unistd.h>

@implementation NSString (BittenAppExtras)
- (NSComparisonResult)localizedCompare:(NSString *)s { return [self compare:s options:0]; }
- (NSComparisonResult)localizedCaseInsensitiveCompare:(NSString *)s { return [self compare:s options:NSCaseInsensitiveSearch]; }
/* The Finder's order: numbers by value, whatever the case. */
- (NSComparisonResult)localizedStandardCompare:(NSString *)s {
    NSComparisonResult r = [self compare:s options:NSCaseInsensitiveSearch | NSNumericSearch];
    return r != NSOrderedSame ? r : [self compare:s options:NSNumericSearch];
}
@end

@implementation NSIndexSet (BittenAppExtras)
- (NSUInteger)countOfIndexesInRange:(NSRange)range {
    __block NSUInteger n = 0;
    [self enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i >= NSMaxRange(range)) *stop = YES;
        else if (i >= range.location) n++;
    }];
    return n;
}
- (NSUInteger)indexLessThanIndex:(NSUInteger)value {
    __block NSUInteger found = NSNotFound;
    [self enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i >= value) *stop = YES;
        else found = i;
    }];
    return found;
}
@end
@implementation NSMutableIndexSet (BittenAppExtras)
- (void)removeIndexesInRange:(NSRange)range { [self removeIndexes:[NSIndexSet indexSetWithIndexesInRange:range]]; }
@end

@implementation NSArray (BittenAppExtras)
- (NSUInteger)indexOfObject:(id)object inRange:(NSRange)range {
    if (NSMaxRange(range) > self.count) [NSException raise:NSRangeException format:@"-[NSArray indexOfObject:inRange:]: range beyond bounds"];
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if ([self[i] isEqual:object]) return i;
    return NSNotFound;
}
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSUInteger)options
                       usingBlock:(void (^)(id object, NSUInteger index, BOOL *stop))block {
    [indexes enumerateIndexesWithOptions:options usingBlock:^(NSUInteger i, BOOL *stop) { block(self[i], i, stop); }];
}
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSUInteger)options
                         passingTest:(BOOL (^)(id object, NSUInteger index, BOOL *stop))test {
    __block NSUInteger found = NSNotFound;
    [indexes enumerateIndexesWithOptions:options usingBlock:^(NSUInteger i, BOOL *stop) {
        if (!test(self[i], i, stop)) return;
        found = i;
        *stop = YES;
    }];
    return found;
}
/* options: 0x100 finds the first equal object, 0x200 the last, and 0x400
 * where the object would go. */
- (NSUInteger)indexOfObject:(id)object inSortedRange:(NSRange)range options:(NSUInteger)options
            usingComparator:(NSComparisonResult (^)(id a, id b))compare {
    if (NSMaxRange(range) > self.count)
        [NSException raise:NSRangeException format:@"-[NSArray indexOfObject:inSortedRange:options:usingComparator:]: range beyond bounds"];
    BOOL last = (options & 0x200) != 0, insert = (options & 0x400) != 0;
    NSUInteger lo = range.location, hi = NSMaxRange(range);
    while (lo < hi) {
        NSUInteger mid = lo + (hi - lo) / 2;
        NSComparisonResult r = compare(self[mid], object);
        if (r == NSOrderedAscending || (last && r == NSOrderedSame)) lo = mid + 1;
        else hi = mid;
    }
    if (insert) return lo;
    if (last) return lo > range.location && compare(self[lo - 1], object) == NSOrderedSame ? lo - 1 : NSNotFound;
    return lo < NSMaxRange(range) && compare(self[lo], object) == NSOrderedSame ? lo : NSNotFound;
}
@end
@implementation NSMutableArray (BittenAppExtras)
- (void)setArray:(NSArray *)other {
    NSArray *objects = [other copy];
    [self removeAllObjects];
    [self addObjectsFromArray:objects];
}
@end

@implementation NSDictionary (BittenFileAttributes)
- (unsigned long long)fileSize { return [self[NSFileSize] unsignedLongLongValue]; }
@end

@implementation NSURL (BittenAppExtras)
+ (NSURL *)fileURLWithPathComponents:(NSArray<NSString *> *)parts {
    return parts.count ? [NSURL fileURLWithPath:[NSString pathWithComponents:parts]] : nil;
}
- (NSString *)relativeString { return self.absoluteString; }
- (BOOL)hasDirectoryPath { return [self.absoluteString hasSuffix:@"/"]; }
- (void)removeCachedResourceValueForKey:(NSString *)key {}
@end

@implementation NSException (BittenAppExtras)
+ (void)raise:(NSExceptionName)name format:(NSString *)format arguments:(va_list)args {
    [[NSException exceptionWithName:name reason:[[NSString alloc] initWithFormat:format arguments:args] userInfo:nil] raise];
}
@end
