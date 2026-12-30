/* NSSortDescriptor. */
#import "FoundationInternal.h"

@interface NSSortDescriptor : NSObject <NSCopying, NSSecureCoding>
@property (readonly, copy) NSString *key;
@property (readonly) BOOL ascending;
@property (readonly) SEL selector;
@property (readonly) NSComparator comparator;
@property (readonly, strong) id reversedSortDescriptor;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr;
- (NSComparisonResult)compareObject:(id)object1 toObject:(id)object2;
- (void)allowEvaluation;
@end

@implementation NSSortDescriptor {
    NSString *_key;
    BOOL _ascending;
    SEL _selector;
    NSComparator _comparator;
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending {
    return [[self alloc] initWithKey:key ascending:ascending selector:@selector(compare:)];
}
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    return [[self alloc] initWithKey:key ascending:ascending selector:selector];
}
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr {
    return [[self alloc] initWithKey:key ascending:ascending comparator:cmptr];
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending {
    return [self initWithKey:key ascending:ascending selector:@selector(compare:)];
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    if ((self = [super init])) {
        _key = [key copy];
        _ascending = ascending;
        _selector = selector ?: @selector(compare:);
    }
    return self;
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr {
    if ((self = [super init])) {
        _key = [key copy];
        _ascending = ascending;
        _comparator = [cmptr copy];
    }
    return self;
}
- (NSString *)key { return _key; }
- (BOOL)ascending { return _ascending; }
- (SEL)selector { return _selector; }
- (NSComparator)comparator { return _comparator; }
- (void)allowEvaluation {}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (_comparator) [NSException raise:NSInvalidArgumentException format:@"*** a sort descriptor with a comparator cannot be archived"];
    [coder encodeObject:_key forKey:@"NSKey"];
    [coder encodeBool:_ascending forKey:@"NSAscending"];
    [coder encodeObject:NSStringFromSelector(_selector) forKey:@"NSSelector"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *selector = [coder decodeObjectForKey:@"NSSelector"];
    return [self initWithKey:[coder decodeObjectForKey:@"NSKey"] ascending:[coder decodeBoolForKey:@"NSAscending"]
                    selector:selector ? NSSelectorFromString(selector) : NULL];
}
- (id)reversedSortDescriptor {
    if (_comparator) return [[NSSortDescriptor alloc] initWithKey:_key ascending:!_ascending comparator:_comparator];
    return [[NSSortDescriptor alloc] initWithKey:_key ascending:!_ascending selector:_selector];
}
- (NSComparisonResult)compareObject:(id)object1 toObject:(id)object2 {
    id v1 = _key.length ? [object1 valueForKeyPath:_key] : object1;
    id v2 = _key.length ? [object2 valueForKeyPath:_key] : object2;
    NSComparisonResult r = NSOrderedSame;
    if (v1 == v2) {
        r = NSOrderedSame;
    } else if (!v1 || v1 == [NSNull null]) {
        r = NSOrderedAscending;
    } else if (!v2 || v2 == [NSNull null]) {
        r = NSOrderedDescending;
    } else if (_comparator) {
        r = _comparator(v1, v2);
    } else {
        SEL s = _selector ?: @selector(compare:);
        if ([v1 respondsToSelector:s])
            r = ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(v1, s, v2);
    }
    if (!_ascending) r = (NSComparisonResult)(-r);
    return r;
}
- (id)copyWithZone:(NSZone *)zone {
    if (_comparator) return [[NSSortDescriptor alloc] initWithKey:_key ascending:_ascending comparator:_comparator];
    return [[NSSortDescriptor alloc] initWithKey:_key ascending:_ascending selector:_selector];
}
@end
