/* NSHashTable and NSMapTable: sets and dictionaries that may hold their
 * members weakly, and may compare them by identity (or as raw pointers)
 * instead of -isEqual:. Entries are kept in buckets by hash (a pointer's
 * own value for identity and opaque keys, -hash otherwise); weak entries
 * whose object went away are dropped when their bucket is looked at, and
 * from the whole table when it is counted or enumerated. */
#import "FoundationInternal.h"

static BOOL is_weak(NSPointerFunctionsOptions o) { return (o & 0xFF) == NSPointerFunctionsWeakMemory; }
/* Raw pointers: neither retained nor sent messages. */
static BOOL is_opaque(NSPointerFunctionsOptions o) {
    return (o & 0xFF) == NSPointerFunctionsOpaqueMemory || (o & 0xFF00) == NSPointerFunctionsOpaquePersonality ||
        (o & 0xFF00) == NSPointerFunctionsIntegerPersonality;
}
static BOOL by_identity(NSPointerFunctionsOptions o) {
    return (o & 0xFF00) == NSPointerFunctionsObjectPointerPersonality || is_opaque(o);
}

/* One stored pointer: weak, strong or raw, as the options say. */
@interface BNTableBox : NSObject {
  @public
    __weak id _weak;
    id _strong;
    __unsafe_unretained id _raw;
    unsigned char _kind;   /* 0 strong, 1 weak, 2 raw */
}
@end
@implementation BNTableBox
/* (Raw pointers are never retained, copied or messaged: the parameter is
 * unretained, and only object kinds are copied in.) */
+ (instancetype)box:(__unsafe_unretained id)object options:(NSPointerFunctionsOptions)o {
    BNTableBox *b = [BNTableBox new];
    if (is_opaque(o)) {
        b->_kind = 2;
        b->_raw = object;
        return b;
    }
    id stored = (o & NSPointerFunctionsCopyIn) ? [object copy] : object;
    if (is_weak(o)) {
        b->_kind = 1;
        b->_weak = stored;
    } else {
        b->_strong = stored;
    }
    return b;
}
- (id)object { return _kind == 2 ? _raw : _kind == 1 ? _weak : _strong; }
/* Whether a weak object went away (raw and strong ones stay). */
- (BOOL)gone { return _kind == 1 && !_weak; }
@end

/* An entry: a key (or member), an optional value, and the key's hash. */
@interface BNTableEntry : NSObject {
  @public
    BNTableBox *key, *value;
    NSUInteger hash;
}
@end
@implementation BNTableEntry
@end

static NSUInteger hash_of(__unsafe_unretained id key, NSPointerFunctionsOptions o) {
    if (by_identity(o)) return (NSUInteger)(uintptr_t)(__bridge void *)key * 0x9E3779B97F4A7C15ull;
    return [key hash];
}
/* A box's pointer, without retaining it (raw pointers are not objects). */
static void *box_ptr(BNTableBox *b) {
    if (b->_kind == 2) return (__bridge void *)b->_raw;
    if (b->_kind == 1) return (__bridge void *)b->_weak;
    return (__bridge void *)b->_strong;
}
/* Whether the stored key is `key`: the same pointer, or (by -isEqual:) an
 * equal object. */
static BOOL same(BNTableBox *stored, __unsafe_unretained id key, NSPointerFunctionsOptions o) {
    void *p = box_ptr(stored);
    if (p == (__bridge void *)key) return YES;
    if (!p || !key || by_identity(o)) return NO;
    return [[stored object] isEqual:key];
}

/* The buckets: hash -> array of entries (CF dictionary with raw integer keys). */
static CFMutableDictionaryRef new_buckets(void) {
    return CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
}
static NSMutableArray<BNTableEntry *> *bucket(CFMutableDictionaryRef b, NSUInteger h, BOOL create) {
    NSMutableArray *list = (__bridge NSMutableArray *)CFDictionaryGetValue(b, (const void *)h);
    if (!list && create) {
        list = [NSMutableArray array];
        CFDictionarySetValue(b, (const void *)h, (__bridge const void *)list);
    }
    return list;
}
/* Drops the gone entries of one bucket; returns how many went. */
static NSUInteger prune_bucket(CFMutableDictionaryRef b, NSUInteger h, NSMutableArray<BNTableEntry *> *list) {
    NSUInteger before = list.count;
    for (NSUInteger i = list.count; i-- > 0;) {
        BNTableEntry *e = list[i];
        if ([e->key gone] || (e->value && [e->value gone])) [list removeObjectAtIndex:i];
    }
    NSUInteger removed = before - list.count;
    if (!list.count) CFDictionaryRemoveValue(b, (const void *)h);
    return removed;
}
/* Every live entry, the gone ones dropped. */
static NSArray<BNTableEntry *> *all_entries(CFMutableDictionaryRef b, NSUInteger *count) {
    CFIndex n = CFDictionaryGetCount(b);
    const void **keys = malloc((size_t)(n ? n : 1) * sizeof *keys);
    const void **values = malloc((size_t)(n ? n : 1) * sizeof *values);
    CFDictionaryGetKeysAndValues(b, keys, values);
    NSMutableArray *out = [NSMutableArray array];
    for (CFIndex i = 0; i < n; i++) {
        NSMutableArray *list = (__bridge NSMutableArray *)values[i];
        *count -= prune_bucket(b, (NSUInteger)keys[i], list);
        [out addObjectsFromArray:list];
    }
    free(keys);
    free(values);
    return out;
}

@implementation NSPointerFunctions {
    NSPointerFunctionsOptions _options;
}
+ (instancetype)pointerFunctionsWithOptions:(NSPointerFunctionsOptions)options {
    return [[self alloc] initWithOptions:options];
}
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options {
    if ((self = [super init])) _options = options;
    return self;
}
- (BOOL)usesWeakReadAndWriteBarriers { return is_weak(_options); }
@end

@implementation NSHashTable {
    CFMutableDictionaryRef _buckets;
    NSUInteger _count;
    NSPointerFunctionsOptions _options;
}

+ (instancetype)hashTableWithOptions:(NSPointerFunctionsOptions)options {
    return [[self alloc] initWithOptions:options capacity:0];
}
+ (instancetype)weakObjectsHashTable { return [self hashTableWithOptions:NSPointerFunctionsWeakMemory]; }
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory capacity:0]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options capacity:(NSUInteger)capacity {
    if ((self = [super init])) {
        _options = options;
        _buckets = new_buckets();
    }
    return self;
}
- (void)dealloc { CFRelease(_buckets); }
- (NSPointerFunctions *)pointerFunctions { return [NSPointerFunctions pointerFunctionsWithOptions:_options]; }

/* Live members, dropping the ones whose weak object is gone. */
- (NSArray *)allObjects {
    @synchronized(self) {
        NSArray<BNTableEntry *> *entries = all_entries(_buckets, &_count);
        NSMutableArray *out = [NSMutableArray arrayWithCapacity:entries.count];
        for (BNTableEntry *e in entries) [out addObject:[e->key object]];
        return out;
    }
}
- (NSUInteger)count { return [self allObjects].count; }
- (id)anyObject { return [self allObjects].firstObject; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:[self allObjects]]; }
- (NSEnumerator *)objectEnumerator { return [[self allObjects] objectEnumerator]; }

- (BNTableEntry *)_bn_entry:(__unsafe_unretained id)object hash:(NSUInteger)h {
    NSMutableArray<BNTableEntry *> *list = bucket(_buckets, h, NO);
    if (!list) return nil;
    _count -= prune_bucket(_buckets, h, list);
    for (BNTableEntry *e in list)
        if (same(e->key, object, _options)) return e;
    return nil;
}
- (id)member:(__unsafe_unretained id)object {
    if (!object) return nil;
    @synchronized(self) {
        BNTableEntry *e = [self _bn_entry:object hash:hash_of(object, _options)];
        if (!e) return nil;
        if (e->key->_kind == 2) return object;   /* a raw pointer: the one asked about */
        return [e->key object];
    }
}
- (BOOL)containsObject:(__unsafe_unretained id)object { return object && [self member:object] != nil; }
- (void)addObject:(__unsafe_unretained id)object {
    if (!object) return;
    @synchronized(self) {
        NSUInteger h = hash_of(object, _options);
        if ([self _bn_entry:object hash:h]) return;
        BNTableEntry *e = [BNTableEntry new];
        e->key = [BNTableBox box:object options:_options];
        e->hash = h;
        [bucket(_buckets, h, YES) addObject:e];
        _count++;
    }
}
- (void)removeObject:(__unsafe_unretained id)object {
    if (!object) return;
    @synchronized(self) {
        NSUInteger h = hash_of(object, _options);
        BNTableEntry *e = [self _bn_entry:object hash:h];
        if (!e) return;
        NSMutableArray *list = bucket(_buckets, h, NO);
        [list removeObjectIdenticalTo:e];
        if (!list.count) CFDictionaryRemoveValue(_buckets, (const void *)h);
        _count--;
    }
}
- (void)removeAllObjects {
    @synchronized(self) {
        CFDictionaryRemoveAllValues(_buckets);
        _count = 0;
    }
}
- (void)unionHashTable:(NSHashTable *)other {
    for (id o in [other allObjects]) [self addObject:o];
}
- (void)minusHashTable:(NSHashTable *)other {
    for (id o in [other allObjects]) [self removeObject:o];
}
- (void)intersectHashTable:(NSHashTable *)other {
    for (id o in [self allObjects])
        if (![other containsObject:o]) [self removeObject:o];
}
- (BOOL)intersectsHashTable:(NSHashTable *)other {
    for (id o in [self allObjects])
        if ([other containsObject:o]) return YES;
    return NO;
}
- (BOOL)isSubsetOfHashTable:(NSHashTable *)other {
    for (id o in [self allObjects])
        if (![other containsObject:o]) return NO;
    return YES;
}
- (BOOL)isEqualToHashTable:(NSHashTable *)other {
    return self.count == other.count && [self isSubsetOfHashTable:other];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained *)buffer count:(NSUInteger)len {
    /* Enumerate a snapshot kept alive by the state's extra slot. */
    /* NSArray keeps its position in state->state and uses extra[0] as the
     * mutation counter; the snapshot it walks lives in extra[1]. */
    if (state->state == 0 && !state->extra[1]) {
        NSArray *snapshot = [self allObjects];
        state->extra[1] = (unsigned long)(__bridge_retained void *)snapshot;
    }
    if (!state->extra[1]) return 0;
    NSArray *snapshot = (__bridge NSArray *)(void *)state->extra[1];
    NSUInteger n = [snapshot countByEnumeratingWithState:state objects:buffer count:len];
    if (n == 0) {
        CFRelease((__bridge CFTypeRef)snapshot);
        state->extra[1] = 0;
    }
    return n;
}
- (id)copyWithZone:(NSZone *)zone {
    NSHashTable *t = [[NSHashTable alloc] initWithOptions:_options capacity:0];
    [t unionHashTable:self];
    return t;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSHashTable %@", [self allObjects]]; }
@end

@implementation NSMapTable {
    CFMutableDictionaryRef _buckets;
    NSUInteger _count;
    NSPointerFunctionsOptions _keyOptions, _valueOptions;
}

+ (instancetype)mapTableWithKeyOptions:(NSPointerFunctionsOptions)k valueOptions:(NSPointerFunctionsOptions)v {
    return [[self alloc] initWithKeyOptions:k valueOptions:v capacity:0];
}
+ (instancetype)strongToStrongObjectsMapTable {
    return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory];
}
+ (instancetype)weakToStrongObjectsMapTable {
    return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsStrongMemory];
}
+ (instancetype)strongToWeakObjectsMapTable {
    return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsWeakMemory];
}
+ (instancetype)weakToWeakObjectsMapTable {
    return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsWeakMemory];
}
- (instancetype)init {
    return [self initWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory capacity:0];
}
- (instancetype)initWithKeyOptions:(NSPointerFunctionsOptions)k valueOptions:(NSPointerFunctionsOptions)v
                          capacity:(NSUInteger)capacity {
    if ((self = [super init])) {
        _keyOptions = k;
        _valueOptions = v;
        _buckets = new_buckets();
    }
    return self;
}
- (void)dealloc { CFRelease(_buckets); }

- (BNTableEntry *)_bn_entry:(__unsafe_unretained id)key hash:(NSUInteger)h {
    NSMutableArray<BNTableEntry *> *list = bucket(_buckets, h, NO);
    if (!list) return nil;
    _count -= prune_bucket(_buckets, h, list);
    for (BNTableEntry *e in list)
        if (same(e->key, key, _keyOptions)) return e;
    return nil;
}
- (id)objectForKey:(__unsafe_unretained id)key {
    if (!key) return nil;
    @synchronized(self) {
        BNTableEntry *e = [self _bn_entry:key hash:hash_of(key, _keyOptions)];
        return e ? [e->value object] : nil;
    }
}
- (void)setObject:(__unsafe_unretained id)object forKey:(__unsafe_unretained id)key {
    if (!key) return;
    if (!object) {
        [self removeObjectForKey:key];
        return;
    }
    @synchronized(self) {
        NSUInteger h = hash_of(key, _keyOptions);
        BNTableEntry *e = [self _bn_entry:key hash:h];
        BNTableBox *v = [BNTableBox box:object options:_valueOptions];
        if (e) {
            e->value = v;
        } else {
            e = [BNTableEntry new];
            e->key = [BNTableBox box:key options:_keyOptions];
            e->value = v;
            e->hash = h;
            [bucket(_buckets, h, YES) addObject:e];
            _count++;
        }
    }
}
- (void)removeObjectForKey:(__unsafe_unretained id)key {
    if (!key) return;
    @synchronized(self) {
        NSUInteger h = hash_of(key, _keyOptions);
        BNTableEntry *e = [self _bn_entry:key hash:h];
        if (!e) return;
        NSMutableArray *list = bucket(_buckets, h, NO);
        [list removeObjectIdenticalTo:e];
        if (!list.count) CFDictionaryRemoveValue(_buckets, (const void *)h);
        _count--;
    }
}
- (void)removeAllObjects {
    @synchronized(self) {
        CFDictionaryRemoveAllValues(_buckets);
        _count = 0;
    }
}
- (NSArray<BNTableEntry *> *)_bn_entries {
    @synchronized(self) { return all_entries(_buckets, &_count); }
}
- (NSUInteger)count { return [self _bn_entries].count; }
- (NSArray *)_bn_liveKeys {
    NSMutableArray *out = [NSMutableArray array];
    for (BNTableEntry *e in [self _bn_entries]) [out addObject:[e->key object]];
    return out;
}
- (NSArray *)_bn_liveValues {
    NSMutableArray *out = [NSMutableArray array];
    for (BNTableEntry *e in [self _bn_entries]) [out addObject:[e->value object]];
    return out;
}
- (NSEnumerator *)keyEnumerator { return [[self _bn_liveKeys] objectEnumerator]; }
- (NSEnumerator *)objectEnumerator { return [[self _bn_liveValues] objectEnumerator]; }
- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (BNTableEntry *e in [self _bn_entries]) d[[e->key object]] = [e->value object];
    return d;
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state
                                  objects:(id __unsafe_unretained *)buffer count:(NSUInteger)len {
    /* NSArray keeps its position in state->state and uses extra[0] as the
     * mutation counter; the snapshot it walks lives in extra[1]. */
    if (state->state == 0 && !state->extra[1]) {
        NSArray *snapshot = [self _bn_liveKeys];
        state->extra[1] = (unsigned long)(__bridge_retained void *)snapshot;
    }
    if (!state->extra[1]) return 0;
    NSArray *snapshot = (__bridge NSArray *)(void *)state->extra[1];
    NSUInteger n = [snapshot countByEnumeratingWithState:state objects:buffer count:len];
    if (n == 0) {
        CFRelease((__bridge CFTypeRef)snapshot);
        state->extra[1] = 0;
    }
    return n;
}
- (id)copyWithZone:(NSZone *)zone {
    NSMapTable *t = [[NSMapTable alloc] initWithKeyOptions:_keyOptions valueOptions:_valueOptions capacity:0];
    for (BNTableEntry *e in [self _bn_entries]) [t setObject:[e->value object] forKey:[e->key object]];
    return t;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSMapTable %@", [self dictionaryRepresentation]]; }
@end
