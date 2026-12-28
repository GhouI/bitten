/* Collection operators in key paths: @count, @sum.price, @unionOfArrays.tags. */
#import "FoundationInternal.h"

static id value_at(id object, NSString *path) { return path.length ? [object valueForKeyPath:path] : object; }

static id operated(NSArray *elements, NSString *name, NSString *path) {
    if ([name isEqualToString:@"count"]) return @(elements.count);
    BOOL distinct = [name hasPrefix:@"distinct"], arrays = [name hasSuffix:@"Arrays"] || [name hasSuffix:@"Sets"];
    if (arrays || [name hasSuffix:@"nionOfObjects"]) {
        NSMutableArray *all = [NSMutableArray array];
        for (id element in elements) {
            id value = value_at(element, path);
            if (!value) continue;
            for (id object in arrays ? value : @[ value ])
                if (object != NSNull.null) [all addObject:object];
        }
        if (!distinct) return all;
        NSSet *set = [NSSet setWithArray:all];
        return [name hasSuffix:@"Sets"] ? (id)set : set.allObjects;
    }
    BOOL least = [name isEqualToString:@"min"], most = [name isEqualToString:@"max"];
    BOOL sum = [name isEqualToString:@"sum"], average = [name isEqualToString:@"avg"];
    if (!least && !most && !sum && !average) {
        [NSException raise:NSInvalidArgumentException format:@"[%@ valueForKeyPath:]: this class does not implement the %@ operation.",
                                                             elements.class, name];
    }
    id best = nil;
    double total = 0;
    long long whole = 0;
    BOOL real = NO;
    for (id element in elements) {
        id value = value_at(element, path);
        if (!value || value == NSNull.null) continue;
        if (sum || average) {
            const char *type = [value isKindOfClass:NSNumber.class] ? [value objCType] : "d";
            real = real || *type == 'd' || *type == 'f' || __builtin_add_overflow(whole, [value longLongValue], &whole);
            total += [value doubleValue];
        } else if (!best || [value compare:best] == (least ? NSOrderedAscending : NSOrderedDescending)) {
            best = value;
        }
    }
    if (average) return @(elements.count ? total / elements.count : 0);
    return sum ? real ? @(total) : @(whole) : best;
}

/* Everything after the operator is its own path; "@count" may go on. */
static id collection_value(id self, NSArray *elements, NSString *path) {
    NSRange dot = [path rangeOfString:@"."];
    NSString *key = dot.length ? [path substringToIndex:dot.location] : path;
    NSString *rest = dot.length ? [path substringFromIndex:NSMaxRange(dot)] : @"";
    if (![key hasPrefix:@"@"]) return value_at([self valueForKey:key], rest);
    return operated(elements, [key substringFromIndex:1], rest);
}
@implementation NSArray (BittenKeyValueOperators)
- (id)valueForKeyPath:(NSString *)path { return collection_value(self, self, path); }
@end
@implementation NSSet (BittenKeyValueOperators)
- (id)valueForKeyPath:(NSString *)path { return collection_value(self, self.allObjects, path); }
@end

/* A collection answers a key with what each of its objects answers. */
@implementation NSArray (BittenKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    if ([key hasPrefix:@"@"]) return operated(self, [key substringFromIndex:1], @"");
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:self.count];
    for (id object in self) [values addObject:[object valueForKey:key] ?: NSNull.null];
    return values;
}
- (void)setValue:(id)value forKey:(NSString *)key {
    for (id object in self) [object setValue:value forKey:key];
}
@end
@implementation NSSet (BittenKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    if ([key hasPrefix:@"@"]) return operated(self.allObjects, [key substringFromIndex:1], @"");
    NSMutableSet *values = [NSMutableSet set];
    for (id object in self) {
        id value = [object valueForKey:key];
        if (value) [values addObject:value];
    }
    return values;
}
- (void)setValue:(id)value forKey:(NSString *)key {
    for (id object in self) [object setValue:value forKey:key];
}
@end
