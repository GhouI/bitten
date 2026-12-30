#import "FoundationInternal.h"

static inline CFSetRef CFSE(NSSet *s) { return (__bridge CFSetRef)s; }
static inline CFMutableSetRef CFMSE(NSSet *s) { return (__bridge CFMutableSetRef)s; }
static BOOL wants_mutable(id self) { return [self isKindOfClass:[NSMutableSet class]]; }

static id make_set(id self, const id __unsafe_unretained objects[], NSUInteger count) {
    CFMutableSetRef m = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
    for (NSUInteger i = 0; i < count; i++) {
        if (!objects[i]) BNRaise("NSInvalidArgumentException", "-[NSSet initWithObjects:count:]: attempt to insert nil object from objects[%lu]", i);
        CFSetAddValue(m, (__bridge const void *)objects[i]);
    }
    if (wants_mutable(self)) return (__bridge_transfer id)m;
    CFSetRef frozen = CFSetCreateCopy(NULL, m);
    CFRelease(m);
    return (__bridge_transfer id)frozen;
}

@implementation NSSet (Foundation)
+ (instancetype)set { return [[self alloc] init]; }
+ (instancetype)setWithObject:(id)object { return [[self alloc] initWithObjects:&object count:1]; }
+ (instancetype)setWithObjects:(const id[])objects count:(NSUInteger)count { return [[self alloc] initWithObjects:objects count:count]; }
+ (instancetype)setWithObjects:(id)first, ... {
    NSMutableArray *m = [NSMutableArray array];
    va_list ap;
    va_start(ap, first);
    for (id o = first; o; o = va_arg(ap, id)) [m addObject:o];
    va_end(ap);
    return [[self alloc] initWithArray:m];
}
+ (instancetype)setWithArray:(NSArray *)array { return [[self alloc] initWithArray:array]; }
- (instancetype)init { return make_set(self, NULL, 0); }
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)count { return make_set(self, objects, count); }
- (instancetype)initWithArray:(NSArray *)array {
    NSUInteger n = array.count;
    void **items = malloc((n ? n : 1) * sizeof(void *));
    CFArrayGetValues((__bridge CFArrayRef)array, CFRangeMake(0, (CFIndex)n), (const void **)items);
    id result = make_set(self, (const id __unsafe_unretained *)(void *)items, n);
    free(items);
    return result;
}
- (instancetype)initWithSet:(NSSet *)set { return [self initWithArray:set.allObjects]; }

- (NSUInteger)count { return (NSUInteger)CFSetGetCount(CFSE(self)); }
- (BOOL)containsObject:(id)object { return object && CFSetContainsValue(CFSE(self), (__bridge const void *)object); }
- (id)member:(id)object { return object ? (__bridge id)CFSetGetValue(CFSE(self), (__bridge const void *)object) : nil; }
- (NSArray *)allObjects {
    NSUInteger n = self.count;
    void **items = malloc((n ? n : 1) * sizeof(void *));
    CFSetGetValues(CFSE(self), (const void **)items);
    NSArray *a = (__bridge_transfer NSArray *)CFArrayCreate(NULL, (const void **)items, (CFIndex)n, &kCFTypeArrayCallBacks);
    free(items);
    return a;
}
- (id)anyObject { return self.allObjects.firstObject; }
- (BOOL)isSubsetOfSet:(NSSet *)other {
    for (id o in self) if (![other containsObject:o]) return NO;
    return YES;
}
- (BOOL)isEqualToSet:(NSSet *)other { return other && other.count == self.count && [self isSubsetOfSet:other]; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[NSSet class]] && [self isEqualToSet:other]); }
- (NSUInteger)hash { return self.count; }
- (BOOL)intersectsSet:(NSSet *)other {
    for (id o in self) if ([other containsObject:o]) return YES;
    return NO;
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, BOOL *))block {
    BOOL stop = NO;
    for (id o in self.allObjects) {
        block(o, &stop);
        if (stop) break;
    }
}
- (NSSet *)setByAddingObject:(id)object {
    NSMutableSet *m = [self mutableCopy];
    [m addObject:object];
    return [m copy];
}
- (NSSet *)setByAddingObjectsFromSet:(NSSet *)other {
    NSMutableSet *m = [self mutableCopy];
    [m unionSet:other];
    return [m copy];
}
- (NSSet *)setByAddingObjectsFromArray:(NSArray *)other {
    NSMutableSet *m = [self mutableCopy];
    [m addObjectsFromArray:other];
    return [m copy];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)len {
    if (state->state == 0) {
        id __autoreleasing snapshot = self.allObjects;
        state->extra[1] = (unsigned long)(__bridge void *)snapshot;
    }
    NSArray *items = (__bridge NSArray *)(void *)state->extra[1];
    NSUInteger n = items.count, start = state->state;
    if (start >= n) return 0;
    NSUInteger take = n - start < len ? n - start : len;
    CFArrayGetValues((__bridge CFArrayRef)items, CFRangeMake((CFIndex)start, (CFIndex)take), (const void **)(void *)buffer);
    state->state = start + take;
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return take;
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFSetCreateCopy(NULL, CFSE(self)); }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableSet alloc] initWithArray:self.allObjects]; }
- (NSString *)description { return [self descriptionWithLocale:nil]; }
- (NSString *)descriptionWithLocale:(id)locale {
    NSMutableString *s = [NSMutableString stringWithString:@"{"];
    BNDescribeList(s, self.allObjects, locale, 0);
    [s appendString:@"}"];
    return s;
}
+ (instancetype)setWithSet:(NSSet *)set { return [[self alloc] initWithSet:set]; }
- (instancetype)initWithObjects:(id)first, ... {
    NSMutableArray *m = [NSMutableArray array];
    va_list ap;
    va_start(ap, first);
    for (id o = first; o; o = va_arg(ap, id)) [m addObject:o];
    va_end(ap);
    return [self initWithArray:m];
}
- (instancetype)initWithSet:(NSSet *)set copyItems:(BOOL)copy {
    return [self initWithArray:copy ? [[NSArray alloc] initWithArray:set.allObjects copyItems:YES] : set.allObjects];
}
- (NSEnumerator *)objectEnumerator { return self.allObjects.objectEnumerator; }
- (void)makeObjectsPerformSelector:(SEL)selector { [self.allObjects makeObjectsPerformSelector:selector]; }
- (void)makeObjectsPerformSelector:(SEL)selector withObject:(id)argument { [self.allObjects makeObjectsPerformSelector:selector withObject:argument]; }
/* A set has no order, so options that ask for one change nothing. */
- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, BOOL *))block { [self enumerateObjectsUsingBlock:block]; }
- (NSSet *)objectsPassingTest:(BOOL (^)(id, BOOL *))test {
    NSMutableSet *found = [NSMutableSet set];
    [self enumerateObjectsUsingBlock:^(id o, BOOL *stop) {
        if (test(o, stop)) [found addObject:o];
    }];
    return found;
}
- (NSSet *)objectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, BOOL *))test { return [self objectsPassingTest:test]; }
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)sortDescriptors {
    return [self.allObjects sortedArrayUsingDescriptors:sortDescriptors];
}
@end

@implementation NSMutableSet (Foundation)
+ (instancetype)setWithCapacity:(NSUInteger)capacity { return [[self alloc] init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return (__bridge_transfer id)CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks); }
- (void)addObject:(id)object {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSMutableSet addObject:]: object cannot be nil");
    CFSetAddValue(CFMSE(self), (__bridge const void *)object);
}
- (void)removeObject:(id)object { if (object) CFSetRemoveValue(CFMSE(self), (__bridge const void *)object); }
- (void)removeAllObjects { CFSetRemoveAllValues(CFMSE(self)); }
- (void)addObjectsFromArray:(NSArray *)array { for (id o in array) [self addObject:o]; }
- (void)setSet:(NSSet *)other {
    NSArray *new = other.allObjects;
    [self removeAllObjects];
    [self addObjectsFromArray:new];
}
- (void)unionSet:(NSSet *)other { for (id o in other.allObjects) [self addObject:o]; }
- (void)minusSet:(NSSet *)other { for (id o in other.allObjects) [self removeObject:o]; }
- (void)intersectSet:(NSSet *)other {
    for (id o in self.allObjects) if (![other containsObject:o]) [self removeObject:o];
}
- (id)copyWithZone:(NSZone *)zone { return (__bridge_transfer id)CFSetCreateCopy(NULL, CFSE(self)); }
@end

/* Each object with how often it was added; equal ones are kept once. */
@implementation NSCountedSet {
    CFMutableDictionaryRef _counts;
    NSMutableSet *_members; /* to find the kept one of equal objects */
}
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    _counts = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    _members = [NSMutableSet set];
    return self;
}
- (instancetype)init { return [self initWithCapacity:0]; }
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)count {
    self = [self initWithCapacity:count];
    for (NSUInteger i = 0; i < count; i++) [self addObject:objects[i]];
    return self;
}
- (instancetype)initWithArray:(NSArray *)array {
    self = [self initWithCapacity:0];
    for (id o in array) [self addObject:o];
    return self;
}
/* Another counted set's counts come along. */
- (instancetype)initWithSet:(NSSet *)set {
    self = [self initWithCapacity:0];
    [self unionSet:set];
    return self;
}
- (void)dealloc { if (_counts) CFRelease(_counts); }
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    self = [self initWithCapacity:0];
    NSArray *objects = [coder decodeObjectForKey:@"BNObjects"], *counts = [coder decodeObjectForKey:@"BNCounts"];
    for (NSUInteger i = 0; i < objects.count && i < counts.count; i++)
        if ([counts[i] unsignedIntegerValue]) [self _bn_setCount:[counts[i] unsignedIntegerValue] of:objects[i]];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    NSArray *objects = self.allObjects;
    NSMutableArray *counts = [NSMutableArray array];
    for (id o in objects) [counts addObject:@([self countForObject:o])];
    [coder encodeObject:objects forKey:@"BNObjects"];
    [coder encodeObject:counts forKey:@"BNCounts"];
}
- (Class)classForCoder { return [NSCountedSet class]; }
- (NSUInteger)countForObject:(id)object { return object ? (NSUInteger)CFDictionaryGetValue(_counts, (__bridge const void *)object) : 0; }
- (NSUInteger)count { return (NSUInteger)CFDictionaryGetCount(_counts); }
- (void)_bn_setCount:(NSUInteger)n of:(id)object {
    if (n) {
        [_members addObject:object];
        CFDictionarySetValue(_counts, (__bridge const void *)[_members member:object], (const void *)n);
    } else {
        CFDictionaryRemoveValue(_counts, (__bridge const void *)object);
        [_members removeObject:object];
    }
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)limit {
    return [_members countByEnumeratingWithState:state objects:buffer count:limit];
}
- (id)member:(id)object { return [_members member:object]; }
- (BOOL)containsObject:(id)object { return [self countForObject:object] != 0; }
- (NSArray *)allObjects { return _members.allObjects; }
- (void)addObject:(id)object {
    if (!object) BNRaise("NSInvalidArgumentException", "-[NSCountedSet addObject:]: object cannot be nil");
    [self _bn_setCount:[self countForObject:object] + 1 of:object];
}
- (void)removeObject:(id)object {
    NSUInteger n = [self countForObject:object];
    if (n) [self _bn_setCount:n - 1 of:object];
}
- (void)removeAllObjects {
    CFDictionaryRemoveAllValues(_counts);
    [_members removeAllObjects];
}
- (void)unionSet:(NSSet *)other {
    for (id o in other.allObjects)
        for (NSUInteger n = [other isKindOfClass:[NSCountedSet class]] ? [(NSCountedSet *)other countForObject:o] : 1; n; n--) [self addObject:o];
}
- (void)minusSet:(NSSet *)other {
    for (id o in other.allObjects)
        for (NSUInteger n = [other isKindOfClass:[NSCountedSet class]] ? [(NSCountedSet *)other countForObject:o] : 1; n; n--) [self removeObject:o];
}
- (void)intersectSet:(NSSet *)other {
    for (id o in self.allObjects)
        if (![other containsObject:o]) [self _bn_setCount:0 of:o];
}
- (id)copyWithZone:(NSZone *)zone { return [[NSCountedSet alloc] initWithSet:self]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSCountedSet alloc] initWithSet:self]; }
- (NSString *)descriptionWithLocale:(id)locale {
    NSMutableArray *items = [NSMutableArray array];
    for (id o in self.allObjects) [items addObject:[NSString stringWithFormat:@"%@ [%lu]", o, [self countForObject:o]]];
    return [NSString stringWithFormat:@"<%@: %p> (%@)", [self class], self, [items componentsJoinedByString:@", "]];
}
@end
