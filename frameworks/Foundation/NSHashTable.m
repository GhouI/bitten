/* NSHashTable, NSMapTable and NSPointerArray: collections of pointers, which
 * NSPointerFunctions say how to keep (strongly, weakly, as they are, or by
 * functions of the program's own), compare and describe. Table entries are
 * kept in buckets by hash; weak entries whose object went away are dropped
 * when their bucket is looked at, and from the whole table when it is counted
 * or enumerated. */
#import "FoundationInternal.h"

enum { MemoryMask = 0xff, PersonalityMask = 0xff00 };

@implementation NSPointerFunctions {
  @package
    NSPointerFunctionsOptions _options;
    /* The callbacks of a table made from C, which get the table too. */
    NSMapTableKeyCallBacks _callbacks;
    BOOL _called;
    __unsafe_unretained id _table;
}
@synthesize hashFunction = _hashFunction, isEqualFunction = _isEqualFunction, sizeFunction = _sizeFunction;
@synthesize descriptionFunction = _descriptionFunction, relinquishFunction = _relinquishFunction, acquireFunction = _acquireFunction;
+ (instancetype)pointerFunctionsWithOptions:(NSPointerFunctionsOptions)options { return [[self alloc] initWithOptions:options]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options {
    if ((self = [super init])) _options = options;
    return self;
}
- (BOOL)usesWeakReadAndWriteBarriers { return (_options & MemoryMask) == NSPointerFunctionsWeakMemory; }
- (id)copyWithZone:(NSZone *)zone {
    NSPointerFunctions *f = [[NSPointerFunctions alloc] initWithOptions:_options];
    f->_hashFunction = _hashFunction, f->_isEqualFunction = _isEqualFunction, f->_sizeFunction = _sizeFunction;
    f->_descriptionFunction = _descriptionFunction, f->_relinquishFunction = _relinquishFunction, f->_acquireFunction = _acquireFunction;
    f->_callbacks = _callbacks, f->_called = _called;
    return f;
}
@end

static NSPointerFunctions *functions(NSPointerFunctionsOptions options) { return [NSPointerFunctions pointerFunctionsWithOptions:options]; }
static BOOL is_weak(NSPointerFunctions *f) { return [f usesWeakReadAndWriteBarriers]; }
/* Raw pointers: neither retained nor sent messages. */
static BOOL is_raw(NSPointerFunctions *f) {
    NSUInteger memory = f->_options & MemoryMask, personality = f->_options & PersonalityMask;
    return f->_called || f.acquireFunction || f.relinquishFunction || (memory != NSPointerFunctionsStrongMemory && memory != NSPointerFunctionsWeakMemory) ||
        (personality != NSPointerFunctionsObjectPersonality && personality != NSPointerFunctionsObjectPointerPersonality);
}
static NSUInteger hash_pointer(const void *p) { return (NSUInteger)(uintptr_t)p * 0x9E3779B97F4A7C15ull; }
static NSUInteger hash_bytes(const uint8_t *p, NSUInteger n) {
    NSUInteger h = 14695981039346656037ull;
    while (n--) h = (h ^ *p++) * 1099511628211ull;
    return h;
}
static NSUInteger hash_of(const void *p, NSPointerFunctions *f) {
    if (f->_called) return f->_callbacks.hash ? f->_callbacks.hash(f->_table, p) : hash_pointer(p);
    if (f.hashFunction) return f.hashFunction(p, f.sizeFunction);
    switch (f->_options & PersonalityMask) {
    case NSPointerFunctionsCStringPersonality: return p ? hash_bytes(p, strlen(p)) : 0;
    case NSPointerFunctionsStructPersonality: return p && f.sizeFunction ? hash_bytes(p, f.sizeFunction(p)) : hash_pointer(p);
    case NSPointerFunctionsObjectPersonality: return is_raw(f) ? hash_pointer(p) : [(__bridge id)p hash];
    default: return hash_pointer(p);
    }
}
static BOOL same(const void *a, const void *b, NSPointerFunctions *f) {
    if (a == b) return YES;
    if (f->_called) return f->_callbacks.isEqual && f->_callbacks.isEqual(f->_table, a, b);
    if (!a || !b) return NO;
    if (f.isEqualFunction) return f.isEqualFunction(a, b, f.sizeFunction);
    switch (f->_options & PersonalityMask) {
    case NSPointerFunctionsCStringPersonality: return !strcmp(a, b);
    case NSPointerFunctionsStructPersonality:
        return f.sizeFunction && f.sizeFunction(a) == f.sizeFunction(b) && !memcmp(a, b, f.sizeFunction(a));
    case NSPointerFunctionsObjectPersonality: return !is_raw(f) && [(__bridge id)a isEqual:(__bridge id)b];
    default: return NO;
    }
}
static NSString *described(const void *p, NSPointerFunctions *f) {
    if (f->_called) return f->_callbacks.describe ? f->_callbacks.describe(f->_table, p) : [NSString stringWithFormat:@"%p", p];
    if (f.descriptionFunction) return f.descriptionFunction(p);
    if (!is_raw(f)) return BNDescribe((__bridge id)p);
    switch (f->_options & PersonalityMask) {
    case NSPointerFunctionsCStringPersonality: return p ? @((const char *)p) : @"(null)";
    case NSPointerFunctionsIntegerPersonality: return [NSString stringWithFormat:@"%ld", (long)p];
    default: return [NSString stringWithFormat:@"%p", p];
    }
}

/* One stored pointer: weak, strong or raw, as its functions say. */
@interface BNTableBox : NSObject {
  @public
    __weak id _weak;
    id _strong;
    void *_raw;
    unsigned char _kind; /* 0 strong, 1 weak, 2 raw */
    NSPointerFunctions *_from; /* what gives a raw pointer up */
}
@end
@implementation BNTableBox
- (void)dealloc {
    if (!_from) return;
    if (_from->_called) {
        if (_from->_callbacks.release) _from->_callbacks.release(_from->_table, _raw);
    } else if (_from.relinquishFunction) {
        _from.relinquishFunction(_raw, _from.sizeFunction);
    } else {
        free(_raw);
    }
}
@end
static BNTableBox *box(const void *p, NSPointerFunctions *f) {
    BNTableBox *b = [BNTableBox new];
    BOOL copy = (f->_options & NSPointerFunctionsCopyIn) != 0;
    if (!is_raw(f)) {
        id object = copy ? [(__bridge id)p copy] : (__bridge id)p;
        if (is_weak(f)) b->_kind = 1, b->_weak = object;
        else b->_strong = object;
        return b;
    }
    b->_kind = 2;
    b->_raw = (void *)p;
    BOOL owned = (f->_options & MemoryMask) == NSPointerFunctionsMallocMemory;
    if (f->_called) {
        if (f->_callbacks.retain) f->_callbacks.retain(f->_table, p);
        if (f->_callbacks.release) b->_from = f;
        return b;
    }
    if (f.acquireFunction) {
        b->_raw = f.acquireFunction(p, f.sizeFunction, copy);
    } else if (copy && owned && p) {
        BOOL text = (f->_options & PersonalityMask) == NSPointerFunctionsCStringPersonality;
        if (!text && !f.sizeFunction) [NSException raise:NSInvalidArgumentException format:@"NSPointerFunctions: copying needs a sizeFunction"];
        NSUInteger n = text ? strlen(p) + 1 : f.sizeFunction(p);
        b->_raw = memcpy(malloc(n ?: 1), p, n);
    }
    if (f.relinquishFunction || owned) b->_from = f;
    return b;
}
static void *box_ptr(BNTableBox *b) {
    return b->_kind == 2 ? b->_raw : b->_kind == 1 ? (__bridge void *)b->_weak : (__bridge void *)b->_strong;
}
/* Whether a weak object went away (raw and strong ones stay). */
static BOOL gone(BNTableBox *b) { return b && b->_kind == 1 && !b->_weak; }

/* An entry: a key (or member), an optional value, and the key's hash. */
@interface BNTableEntry : NSObject {
  @public
    BNTableBox *key, *value;
    NSUInteger hash;
}
@end
@implementation BNTableEntry
@end

/* The buckets: hash -> array of entries (CF dictionary with raw integer keys). */
@interface BNTable : NSObject {
  @public
    CFMutableDictionaryRef _buckets;
    NSPointerFunctions *_keys, *_values;
}
@end
@implementation BNTable
- (instancetype)init {
    if ((self = [super init])) _buckets = CFDictionaryCreateMutable(NULL, 0, NULL, &kCFTypeDictionaryValueCallBacks);
    return self;
}
- (void)dealloc { CFRelease(_buckets); }
@end
/* Drops the gone entries of one bucket. */
static void prune(BNTable *t, NSUInteger h, NSMutableArray<BNTableEntry *> *list) {
    for (NSUInteger i = list.count; i-- > 0;)
        if (gone(list[i]->key) || gone(list[i]->value)) [list removeObjectAtIndex:i];
    if (!list.count) CFDictionaryRemoveValue(t->_buckets, (const void *)h);
}
static BNTableEntry *find(BNTable *t, const void *key) {
    NSUInteger h = hash_of(key, t->_keys);
    NSMutableArray<BNTableEntry *> *list = (__bridge NSMutableArray *)CFDictionaryGetValue(t->_buckets, (const void *)h);
    if (!list) return nil;
    prune(t, h, list);
    for (BNTableEntry *e in list)
        if (same(box_ptr(e->key), key, t->_keys)) return e;
    return nil;
}
static void put(BNTable *t, const void *key, const void *value) {
    BNTableEntry *e = find(t, key);
    if (e) {
        if (t->_values) e->value = box(value, t->_values);
        return;
    }
    e = [BNTableEntry new];
    e->key = box(key, t->_keys);
    if (t->_values) e->value = box(value, t->_values);
    e->hash = hash_of(key, t->_keys);
    NSMutableArray *list = (__bridge NSMutableArray *)CFDictionaryGetValue(t->_buckets, (const void *)e->hash);
    if (list) [list addObject:e];
    else CFDictionarySetValue(t->_buckets, (const void *)e->hash, (__bridge const void *)[NSMutableArray arrayWithObject:e]);
}
static void drop(BNTable *t, const void *key) {
    BNTableEntry *e = find(t, key);
    if (!e) return;
    NSMutableArray *list = (__bridge NSMutableArray *)CFDictionaryGetValue(t->_buckets, (const void *)e->hash);
    [list removeObjectIdenticalTo:e];
    if (!list.count) CFDictionaryRemoveValue(t->_buckets, (const void *)e->hash);
}
/* Every live entry, the gone ones dropped. */
static NSArray<BNTableEntry *> *entries(BNTable *t) {
    CFIndex n = CFDictionaryGetCount(t->_buckets);
    const void **keys = malloc((size_t)(n ?: 1) * sizeof *keys), **lists = malloc((size_t)(n ?: 1) * sizeof *lists);
    CFDictionaryGetKeysAndValues(t->_buckets, keys, lists);
    NSMutableArray *out = [NSMutableArray array];
    for (CFIndex i = 0; i < n; i++) {
        NSMutableArray *list = (__bridge NSMutableArray *)lists[i];
        CFRetain(lists[i]);
        prune(t, (NSUInteger)keys[i], list);
        [out addObjectsFromArray:list];
        CFRelease(lists[i]);
    }
    free(keys);
    free(lists);
    return out;
}
/* A snapshot of the pointers, kept alive by the state's extra slot. */
static NSUInteger enumerate(BNTable *t, NSFastEnumerationState *state, void **buffer, NSUInteger limit) {
    if (!state->state) {
        @synchronized(t) { state->extra[1] = (unsigned long)(__bridge_retained void *)entries(t); }
        state->state = 1;
    }
    if (!state->extra[1]) return 0;
    NSArray<BNTableEntry *> *all = (__bridge NSArray *)(void *)state->extra[1];
    NSUInteger n = 0;
    while (n < limit && state->state - 1 < all.count) buffer[n++] = box_ptr(all[state->state++ - 1]->key);
    if (!n) {
        CFRelease((CFTypeRef)state->extra[1]);
        state->extra[1] = 0;
    }
    state->itemsPtr = (id __unsafe_unretained *)(void *)buffer;
    state->mutationsPtr = &state->extra[0];
    return n;
}
static NSArray *objects(BNTable *t, BOOL values) {
    @synchronized(t) {
        NSMutableArray *out = [NSMutableArray array];
        for (BNTableEntry *e in entries(t)) {
            id object = (__bridge id)box_ptr(values ? e->value : e->key);
            if (object) [out addObject:object];
        }
        return out;
    }
}
static NSString *table_text(BNTable *t) {
    NSMutableString *s = [NSMutableString string];
    @synchronized(t) {
        for (BNTableEntry *e in entries(t)) {
            [s appendFormat:@"\n    %@", described(box_ptr(e->key), t->_keys)];
            if (t->_values) [s appendFormat:@" = %@", described(box_ptr(e->value), t->_values)];
        }
    }
    return s;
}

@implementation NSHashTable {
  @package
    BNTable *_t;
}
+ (instancetype)hashTableWithOptions:(NSPointerFunctionsOptions)options { return [[self alloc] initWithOptions:options capacity:0]; }
+ (instancetype)weakObjectsHashTable { return [self hashTableWithOptions:NSPointerFunctionsWeakMemory]; }
+ (id)hashTableWithWeakObjects { return [self weakObjectsHashTable]; }
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory capacity:0]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options capacity:(NSUInteger)capacity {
    return [self initWithPointerFunctions:functions(options) capacity:capacity];
}
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)f capacity:(NSUInteger)capacity {
    if ((self = [super init])) {
        _t = [BNTable new];
        _t->_keys = [f copy];
        _t->_keys->_table = self;
    }
    return self;
}
- (void)dealloc { CFDictionaryRemoveAllValues(_t->_buckets); }
- (NSPointerFunctions *)pointerFunctions { return [_t->_keys copy]; }
- (NSArray *)allObjects { return objects(_t, NO); }
- (NSUInteger)count { @synchronized(_t) { return entries(_t).count; } }
- (id)anyObject { return self.allObjects.firstObject; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:self.allObjects]; }
- (NSEnumerator *)objectEnumerator { return [self.allObjects objectEnumerator]; }
- (id)member:(__unsafe_unretained id)object {
    if (!object) return nil;
    @synchronized(_t) {
        BNTableEntry *e = find(_t, (__bridge void *)object);
        return e ? (__bridge id)box_ptr(e->key) : nil;
    }
}
- (BOOL)containsObject:(__unsafe_unretained id)object { @synchronized(_t) { return object && find(_t, (__bridge void *)object); } }
- (void)addObject:(__unsafe_unretained id)object {
    if (object) @synchronized(_t) { put(_t, (__bridge void *)object, NULL); }
}
- (void)removeObject:(__unsafe_unretained id)object {
    if (object) @synchronized(_t) { drop(_t, (__bridge void *)object); }
}
- (void)removeAllObjects { @synchronized(_t) { CFDictionaryRemoveAllValues(_t->_buckets); } }
- (void)unionHashTable:(NSHashTable *)other {
    for (BNTableEntry *e in entries(other->_t)) @synchronized(_t) { put(_t, box_ptr(e->key), NULL); }
}
- (void)minusHashTable:(NSHashTable *)other {
    for (BNTableEntry *e in entries(other->_t)) @synchronized(_t) { drop(_t, box_ptr(e->key)); }
}
- (void)intersectHashTable:(NSHashTable *)other {
    for (BNTableEntry *e in entries(_t))
        if (!find(other->_t, box_ptr(e->key))) @synchronized(_t) { drop(_t, box_ptr(e->key)); }
}
- (BOOL)intersectsHashTable:(NSHashTable *)other {
    for (BNTableEntry *e in entries(_t))
        if (find(other->_t, box_ptr(e->key))) return YES;
    return NO;
}
- (BOOL)isSubsetOfHashTable:(NSHashTable *)other {
    for (BNTableEntry *e in entries(_t))
        if (!find(other->_t, box_ptr(e->key))) return NO;
    return YES;
}
- (BOOL)isEqualToHashTable:(NSHashTable *)other { return self.count == other.count && [self isSubsetOfHashTable:other]; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[NSHashTable class]] && [self isEqualToHashTable:other]); }
- (NSUInteger)hash { return self.count; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained *)buffer count:(NSUInteger)limit {
    return enumerate(_t, state, (void **)(void *)buffer, limit);
}
- (id)copyWithZone:(NSZone *)zone {
    NSHashTable *copy = [[NSHashTable alloc] initWithPointerFunctions:_t->_keys capacity:0];
    [copy unionHashTable:self];
    return copy;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSHashTable {%@\n}", table_text(_t)]; }
@end

@implementation NSMapTable {
  @package
    BNTable *_t;
}
+ (instancetype)mapTableWithKeyOptions:(NSPointerFunctionsOptions)k valueOptions:(NSPointerFunctionsOptions)v {
    return [[self alloc] initWithKeyOptions:k valueOptions:v capacity:0];
}
+ (instancetype)strongToStrongObjectsMapTable { return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory]; }
+ (instancetype)weakToStrongObjectsMapTable { return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsStrongMemory]; }
+ (instancetype)strongToWeakObjectsMapTable { return [self mapTableWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsWeakMemory]; }
+ (instancetype)weakToWeakObjectsMapTable { return [self mapTableWithKeyOptions:NSPointerFunctionsWeakMemory valueOptions:NSPointerFunctionsWeakMemory]; }
+ (id)mapTableWithStrongToStrongObjects { return [self strongToStrongObjectsMapTable]; }
+ (id)mapTableWithWeakToStrongObjects { return [self weakToStrongObjectsMapTable]; }
+ (id)mapTableWithStrongToWeakObjects { return [self strongToWeakObjectsMapTable]; }
+ (id)mapTableWithWeakToWeakObjects { return [self weakToWeakObjectsMapTable]; }
- (instancetype)init { return [self initWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory capacity:0]; }
- (instancetype)initWithKeyOptions:(NSPointerFunctionsOptions)k valueOptions:(NSPointerFunctionsOptions)v capacity:(NSUInteger)capacity {
    return [self initWithKeyPointerFunctions:functions(k) valuePointerFunctions:functions(v) capacity:capacity];
}
- (instancetype)initWithKeyPointerFunctions:(NSPointerFunctions *)k valuePointerFunctions:(NSPointerFunctions *)v capacity:(NSUInteger)capacity {
    if ((self = [super init])) {
        _t = [BNTable new];
        _t->_keys = [k copy];
        _t->_values = [v copy];
        _t->_keys->_table = _t->_values->_table = self;
    }
    return self;
}
- (void)dealloc { CFDictionaryRemoveAllValues(_t->_buckets); }
- (NSPointerFunctions *)keyPointerFunctions { return [_t->_keys copy]; }
- (NSPointerFunctions *)valuePointerFunctions { return [_t->_values copy]; }
- (id)objectForKey:(__unsafe_unretained id)key {
    if (!key && !is_raw(_t->_keys)) return nil;
    @synchronized(_t) {
        BNTableEntry *e = find(_t, (__bridge void *)key);
        return e ? (__bridge id)box_ptr(e->value) : nil;
    }
}
- (void)setObject:(__unsafe_unretained id)object forKey:(__unsafe_unretained id)key {
    if (!key && !is_raw(_t->_keys)) return;
    @synchronized(_t) {
        if (!object && !is_raw(_t->_values)) drop(_t, (__bridge void *)key);
        else put(_t, (__bridge void *)key, (__bridge void *)object);
    }
}
- (void)removeObjectForKey:(__unsafe_unretained id)key {
    if (key || is_raw(_t->_keys)) @synchronized(_t) { drop(_t, (__bridge void *)key); }
}
- (void)removeAllObjects { @synchronized(_t) { CFDictionaryRemoveAllValues(_t->_buckets); } }
- (NSUInteger)count { @synchronized(_t) { return entries(_t).count; } }
- (NSEnumerator *)keyEnumerator { return [objects(_t, NO) objectEnumerator]; }
- (NSEnumerator *)objectEnumerator { return [objects(_t, YES) objectEnumerator]; }
- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    @synchronized(_t) {
        for (BNTableEntry *e in entries(_t)) {
            id key = (__bridge id)box_ptr(e->key), value = (__bridge id)box_ptr(e->value);
            if (key && value) d[key] = value;
        }
    }
    return d;
}
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[NSMapTable class]] && NSCompareMapTables(self, other)); }
- (NSUInteger)hash { return self.count; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained *)buffer count:(NSUInteger)limit {
    return enumerate(_t, state, (void **)(void *)buffer, limit);
}
- (id)copyWithZone:(NSZone *)zone {
    NSMapTable *copy = [[NSMapTable alloc] initWithKeyPointerFunctions:_t->_keys valuePointerFunctions:_t->_values capacity:0];
    @synchronized(_t) {
        for (BNTableEntry *e in entries(_t)) put(copy->_t, box_ptr(e->key), box_ptr(e->value));
    }
    return copy;
}
- (NSString *)description { return [NSString stringWithFormat:@"NSMapTable {%@\n}", table_text(_t)]; }
@end

/* An array that may hold NULL and is as long as it is told to be. */
@implementation NSPointerArray {
    NSMutableArray *_slots; /* BNTableBox, or NSNull for NULL */
    NSPointerFunctions *_functions;
}
+ (NSPointerArray *)strongObjectsPointerArray { return [[self alloc] initWithOptions:NSPointerFunctionsStrongMemory]; }
+ (NSPointerArray *)weakObjectsPointerArray { return [[self alloc] initWithOptions:NSPointerFunctionsWeakMemory]; }
+ (id)pointerArrayWithStrongObjects { return [self strongObjectsPointerArray]; }
+ (id)pointerArrayWithWeakObjects { return [self weakObjectsPointerArray]; }
+ (NSPointerArray *)pointerArrayWithOptions:(NSPointerFunctionsOptions)options { return [[self alloc] initWithOptions:options]; }
+ (NSPointerArray *)pointerArrayWithPointerFunctions:(NSPointerFunctions *)f { return [[self alloc] initWithPointerFunctions:f]; }
- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options { return [self initWithPointerFunctions:functions(options)]; }
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)f {
    if ((self = [super init])) {
        _slots = [NSMutableArray array];
        _functions = [f copy];
    }
    return self;
}
- (NSPointerFunctions *)pointerFunctions { return [_functions copy]; }
- (id)copyWithZone:(NSZone *)zone {
    NSPointerArray *copy = [[NSPointerArray alloc] initWithPointerFunctions:_functions];
    for (NSUInteger i = 0; i < self.count; i++) [copy addPointer:[self pointerAtIndex:i]];
    return copy;
}
- (id)_bn_slot:(void *)pointer { return pointer ? box(pointer, _functions) : [NSNull null]; }
- (void)_bn_check:(NSUInteger)index limit:(NSUInteger)limit {
    if (index >= limit)
        [NSException raise:NSRangeException format:@"attempt to access pointer at index %lu beyond bounds %lu", index, limit];
}
- (NSUInteger)count { return _slots.count; }
- (void)setCount:(NSUInteger)count {
    while (_slots.count > count) [_slots removeLastObject];
    while (_slots.count < count) [_slots addObject:[NSNull null]];
}
- (void *)pointerAtIndex:(NSUInteger)index {
    [self _bn_check:index limit:_slots.count];
    id slot = _slots[index];
    return slot == [NSNull null] ? NULL : box_ptr(slot);
}
- (void)addPointer:(void *)pointer { [_slots addObject:[self _bn_slot:pointer]]; }
- (void)removePointerAtIndex:(NSUInteger)index {
    [self _bn_check:index limit:_slots.count];
    [_slots removeObjectAtIndex:index];
}
- (void)insertPointer:(void *)pointer atIndex:(NSUInteger)index {
    [self _bn_check:index limit:_slots.count + 1];
    [_slots insertObject:[self _bn_slot:pointer] atIndex:index];
}
- (void)replacePointerAtIndex:(NSUInteger)index withPointer:(void *)pointer {
    [self _bn_check:index limit:_slots.count];
    _slots[index] = [self _bn_slot:pointer];
}
- (void)compact {
    for (NSUInteger i = _slots.count; i-- > 0;)
        if (![self pointerAtIndex:i]) [_slots removeObjectAtIndex:i];
}
- (NSArray *)allObjects {
    NSMutableArray *all = [NSMutableArray array];
    for (NSUInteger i = 0; i < _slots.count; i++) {
        void *pointer = [self pointerAtIndex:i];
        if (pointer) [all addObject:(__bridge id)pointer];
    }
    return all;
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)limit {
    NSUInteger n = 0;
    while (n < limit && state->state < _slots.count) ((void **)(void *)buffer)[n++] = [self pointerAtIndex:state->state++];
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return n;
}
@end

/* The tables from C, which are the caller's until NSFree... Keys and items of
 * the ready-made kinds: */
static NSUInteger object_hash(id table, const void *p) { return p ? [(__bridge id)p hash] : 0; }
static BOOL object_equal(id table, const void *a, const void *b) { return a == b || (a && b && [(__bridge id)a isEqual:(__bridge id)b]); }
static void object_retain(id table, const void *p) { if (p) CFRetain(p); }
static void object_release(id table, void *p) { if (p) CFRelease(p); }
static NSString *object_text(id table, const void *p) { return BNDescribe((__bridge id)p); }
static void owned_release(id table, void *p) { free(p); }
static NSString *integer_text(id table, const void *p) { return [NSString stringWithFormat:@"%ld", (long)p]; }
static NSString *int_text(id table, const void *p) { return [NSString stringWithFormat:@"%d", (int)(intptr_t)p]; }
/* A structure is known by its first field, a pointer or integer. */
static NSUInteger struct_hash(id table, const void *p) { return p ? hash_pointer((const void *)(uintptr_t)*(const int *)p) : 0; }
static BOOL struct_equal(id table, const void *a, const void *b) { return a == b || (a && b && *(const int *)a == *(const int *)b); }

const NSMapTableKeyCallBacks NSIntegerMapKeyCallBacks = {.describe = integer_text, .notAKeyMarker = NSNotAnIntegerMapKey},
                             NSIntMapKeyCallBacks = {.describe = int_text, .notAKeyMarker = NSNotAnIntMapKey},
                             NSNonOwnedPointerMapKeyCallBacks = {.notAKeyMarker = NULL},
                             NSNonOwnedPointerOrNullMapKeyCallBacks = {.notAKeyMarker = NSNotAPointerMapKey},
                             NSNonRetainedObjectMapKeyCallBacks = {object_hash, object_equal, NULL, NULL, object_text, NULL},
                             NSObjectMapKeyCallBacks = {object_hash, object_equal, object_retain, object_release, object_text, NULL},
                             NSOwnedPointerMapKeyCallBacks = {.release = owned_release, .notAKeyMarker = NULL};
const NSMapTableValueCallBacks NSIntegerMapValueCallBacks = {NULL, NULL, integer_text}, NSIntMapValueCallBacks = {NULL, NULL, int_text},
                               NSNonOwnedPointerMapValueCallBacks = {NULL, NULL, NULL},
                               NSObjectMapValueCallBacks = {object_retain, object_release, object_text},
                               NSNonRetainedObjectMapValueCallBacks = {NULL, NULL, object_text},
                               NSOwnedPointerMapValueCallBacks = {NULL, owned_release, NULL};
const NSHashTableCallBacks NSIntegerHashCallBacks = {.describe = integer_text}, NSIntHashCallBacks = {.describe = int_text},
                           NSNonOwnedPointerHashCallBacks = {0},
                           NSNonRetainedObjectHashCallBacks = {object_hash, object_equal, NULL, NULL, object_text},
                           NSObjectHashCallBacks = {object_hash, object_equal, object_retain, object_release, object_text},
                           NSOwnedObjectIdentityHashCallBacks = {NULL, NULL, object_retain, object_release, object_text},
                           NSOwnedPointerHashCallBacks = {.release = owned_release},
                           NSPointerToStructHashCallBacks = {struct_hash, struct_equal, NULL, NULL, NULL};

static id owned(id table) {
    if (table) CFRetain((__bridge CFTypeRef)table);
    return table;
}
static NSPointerFunctions *calling(NSMapTableKeyCallBacks callbacks) {
    NSPointerFunctions *f = functions(NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality);
    f->_callbacks = callbacks;
    f->_called = YES;
    return f;
}
NSMapTable *NSCreateMapTable(NSMapTableKeyCallBacks keys, NSMapTableValueCallBacks values, NSUInteger capacity) {
    NSMapTableKeyCallBacks v = {.retain = values.retain, .release = values.release, .describe = values.describe};
    return owned([[NSMapTable alloc] initWithKeyPointerFunctions:calling(keys) valuePointerFunctions:calling(v) capacity:capacity]);
}
NSMapTable *NSCreateMapTableWithZone(NSMapTableKeyCallBacks keys, NSMapTableValueCallBacks values, NSUInteger capacity, NSZone *zone) {
    return NSCreateMapTable(keys, values, capacity);
}
NSMapTable *NSCopyMapTableWithZone(NSMapTable *table, NSZone *zone) { return owned([table copy]); }
void NSResetMapTable(NSMapTable *table) { [table removeAllObjects]; }
NSUInteger NSCountMapTable(NSMapTable *table) { return table.count; }
void *NSMapGet(NSMapTable *table, const void *key) {
    if (!table) return NULL;
    @synchronized(table->_t) {
        BNTableEntry *e = !key && !is_raw(table->_t->_keys) ? nil : find(table->_t, key);
        return e ? box_ptr(e->value) : NULL;
    }
}
BOOL NSMapMember(NSMapTable *table, const void *key, void **original, void **value) {
    @synchronized(table->_t) {
        BNTableEntry *e = !key && !is_raw(table->_t->_keys) ? nil : find(table->_t, key);
        if (e && original) *original = box_ptr(e->key);
        if (e && value) *value = box_ptr(e->value);
        return e != nil;
    }
}
void NSMapInsert(NSMapTable *table, const void *key, const void *value) {
    NSPointerFunctions *f = table->_t->_keys;
    if (f->_called ? key == f->_callbacks.notAKeyMarker && (key || f->_callbacks.hash || f->_callbacks.release) : !key && !is_raw(f))
        [NSException raise:NSInvalidArgumentException format:@"NSMapInsert: %p is not a key of this table", key];
    @synchronized(table->_t) { put(table->_t, key, value); }
}
void *NSMapInsertIfAbsent(NSMapTable *table, const void *key, const void *value) {
    void *kept = NULL;
    if (NSMapMember(table, key, &kept, NULL)) return kept;
    NSMapInsert(table, key, value);
    return NULL;
}
void NSMapInsertKnownAbsent(NSMapTable *table, const void *key, const void *value) {
    if (NSMapMember(table, key, NULL, NULL)) [NSException raise:NSInvalidArgumentException format:@"NSMapInsertKnownAbsent: %p is in the table", key];
    NSMapInsert(table, key, value);
}
void NSMapRemove(NSMapTable *table, const void *key) {
    if (key || is_raw(table->_t->_keys)) @synchronized(table->_t) { drop(table->_t, key); }
}
static void *snapshot(BNTable *t) { @synchronized(t) { return (__bridge_retained void *)entries(t); } }
static BNTableEntry *next(NSUInteger *at, void **all) {
    NSArray *list = (__bridge NSArray *)*all;
    return *at < list.count ? list[(*at)++] : nil;
}
NSMapEnumerator NSEnumerateMapTable(NSMapTable *table) { return (NSMapEnumerator){0, 0, table ? snapshot(table->_t) : NULL}; }
void NSEndMapTableEnumeration(NSMapEnumerator *e) {
    if (e->_bs) CFRelease(e->_bs);
    e->_bs = NULL;
}
BOOL NSNextMapEnumeratorPair(NSMapEnumerator *e, void **key, void **value) {
    BNTableEntry *entry = next(&e->_pi, &e->_bs);
    if (!entry) {
        NSEndMapTableEnumeration(e);
        return NO;
    }
    if (key) *key = box_ptr(entry->key);
    if (value) *value = box_ptr(entry->value);
    return YES;
}
BOOL NSCompareMapTables(NSMapTable *a, NSMapTable *b) {
    if (a == b) return YES;
    if (!a || !b || a.count != b.count) return NO;
    for (BNTableEntry *e in entries(a->_t)) {
        BNTableEntry *other = find(b->_t, box_ptr(e->key));
        if (!other || !same(box_ptr(e->value), box_ptr(other->value), a->_t->_values)) return NO;
    }
    return YES;
}
NSString *NSStringFromMapTable(NSMapTable *table) { return table_text(table->_t); }
NSArray *NSAllMapTableKeys(NSMapTable *table) { return table ? objects(table->_t, NO) : @[]; }
NSArray *NSAllMapTableValues(NSMapTable *table) { return table ? objects(table->_t, YES) : @[]; }

NSHashTable *NSCreateHashTable(NSHashTableCallBacks c, NSUInteger capacity) {
    NSMapTableKeyCallBacks k = {(void *)c.hash, (void *)c.isEqual, (void *)c.retain, (void *)c.release, (void *)c.describe, NULL};
    return owned([[NSHashTable alloc] initWithPointerFunctions:calling(k) capacity:capacity]);
}
NSHashTable *NSCreateHashTableWithZone(NSHashTableCallBacks callbacks, NSUInteger capacity, NSZone *zone) { return NSCreateHashTable(callbacks, capacity); }
NSHashTable *NSCopyHashTableWithZone(NSHashTable *table, NSZone *zone) { return owned([table copy]); }
void NSResetHashTable(NSHashTable *table) { [table removeAllObjects]; }
NSUInteger NSCountHashTable(NSHashTable *table) { return table.count; }
BOOL NSCompareHashTables(NSHashTable *a, NSHashTable *b) { return a == b || (a && b && [a isEqualToHashTable:b]); }
void *NSHashGet(NSHashTable *table, const void *p) {
    if (!table || (!p && !is_raw(table->_t->_keys))) return NULL;
    @synchronized(table->_t) {
        BNTableEntry *e = find(table->_t, p);
        return e ? box_ptr(e->key) : NULL;
    }
}
static void hash_put(NSHashTable *table, const void *p) {
    if (!p && !is_raw(table->_t->_keys)) [NSException raise:NSInvalidArgumentException format:@"NSHashInsert: NULL is not an item of this table"];
    @synchronized(table->_t) { put(table->_t, p, NULL); }
}
/* The new item takes the place of an equal one. */
void NSHashInsert(NSHashTable *table, const void *p) {
    void *kept = NSHashGet(table, p);
    if (kept && kept == p) return;
    NSHashRemove(table, p);
    hash_put(table, p);
}
void *NSHashInsertIfAbsent(NSHashTable *table, const void *p) {
    void *kept = NSHashGet(table, p);
    if (!kept) hash_put(table, p);
    return kept;
}
void NSHashInsertKnownAbsent(NSHashTable *table, const void *p) {
    if (NSHashGet(table, p)) [NSException raise:NSInvalidArgumentException format:@"NSHashInsertKnownAbsent: %p is in the table", p];
    hash_put(table, p);
}
void NSHashRemove(NSHashTable *table, const void *p) {
    if (p || is_raw(table->_t->_keys)) @synchronized(table->_t) { drop(table->_t, p); }
}
NSHashEnumerator NSEnumerateHashTable(NSHashTable *table) { return (NSHashEnumerator){0, 0, table ? snapshot(table->_t) : NULL}; }
void NSEndHashTableEnumeration(NSHashEnumerator *e) {
    if (e->_bs) CFRelease(e->_bs);
    e->_bs = NULL;
}
void *NSNextHashEnumeratorItem(NSHashEnumerator *e) {
    BNTableEntry *entry = next(&e->_pi, &e->_bs);
    if (!entry) NSEndHashTableEnumeration(e);
    return entry ? box_ptr(entry->key) : NULL;
}
NSString *NSStringFromHashTable(NSHashTable *table) { return table_text(table->_t); }
NSArray *NSAllHashTableObjects(NSHashTable *table) { return table ? table.allObjects : @[]; }

void NSFreeMapTable(NSMapTable *table) {
    [table removeAllObjects];
    if (table) CFRelease((__bridge CFTypeRef)table);
}
void NSFreeHashTable(NSHashTable *table) {
    [table removeAllObjects];
    if (table) CFRelease((__bridge CFTypeRef)table);
}
