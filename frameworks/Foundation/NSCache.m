/* NSCache: a dictionary with limits that evicts the oldest. */
#import "FoundationInternal.h"

/* Keys are retained, not copied (unlike a dictionary's): programs key
 * caches with their own objects, which need not be copyable. */
@implementation NSCache {
    CFMutableDictionaryRef _objects, _costs;
    NSMutableArray *_order;
    NSUInteger _totalCost, _countLimit, _totalCostLimit;
    NSString *_name;
    BOOL _evicts;
    __weak id<NSCacheDelegate> _delegate;
}
- (instancetype)init {
    self = [super init];
    _objects = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    _costs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    _order = [NSMutableArray array];
    _name = @"";
    _evicts = YES;
    return self;
}
- (void)dealloc {
    CFRelease(_objects);
    CFRelease(_costs);
}
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { _name = [n copy] ?: @""; }
- (id<NSCacheDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSCacheDelegate>)d { _delegate = d; }
- (NSUInteger)countLimit { return _countLimit; }
- (void)setCountLimit:(NSUInteger)l {
    _countLimit = l;
    [self _bn_trim];
}
- (NSUInteger)totalCostLimit { return _totalCostLimit; }
- (void)setTotalCostLimit:(NSUInteger)l {
    _totalCostLimit = l;
    [self _bn_trim];
}
- (BOOL)evictsObjectsWithDiscardedContent { return _evicts; }
- (void)setEvictsObjectsWithDiscardedContent:(BOOL)b { _evicts = b; }
- (id)objectForKey:(id)key {
    if (!key) return nil;
    @synchronized(self) {
        id found = (__bridge id)CFDictionaryGetValue(_objects, (__bridge const void *)key);
        if (_evicts && [found conformsToProtocol:@protocol(NSDiscardableContent)] && [(id<NSDiscardableContent>)found isContentDiscarded]) {
            [self _bn_forget:key];
            found = nil;
        }
        if (getenv("BITTEN_CACHE_DEBUG"))
            fprintf(stderr, "bitten: cache %p '%s' %s key %s %s (%lu entries)\n", (__bridge void *)self, _name.UTF8String,
                    found ? "hit" : "miss", object_getClassName(key), [[key description] UTF8String] ?: "",
                    (unsigned long)CFDictionaryGetCount(_objects));
        return found;
    }
}
- (void)setObject:(id)obj forKey:(id)key { [self setObject:obj forKey:key cost:0]; }
- (void)_bn_forget:(id)key {
    _totalCost -= (NSUInteger)CFDictionaryGetValue(_costs, (__bridge const void *)key);
    CFDictionaryRemoveValue(_objects, (__bridge const void *)key);
    CFDictionaryRemoveValue(_costs, (__bridge const void *)key);
    for (NSUInteger i = 0; i < _order.count; i++)
        if ([_order[i] isEqual:key]) {
            [_order removeObjectAtIndex:i];
            break;
        }
}
- (void)setObject:(id)obj forKey:(id)key cost:(NSUInteger)cost {
    if (!key) return;
    if (!obj) {
        [self removeObjectForKey:key];
        return;
    }
    @synchronized(self) {
        if (CFDictionaryContainsKey(_objects, (__bridge const void *)key)) [self _bn_forget:key];
        CFDictionarySetValue(_objects, (__bridge const void *)key, (__bridge const void *)obj);
        CFDictionarySetValue(_costs, (__bridge const void *)key, (const void *)cost);
        _totalCost += cost;
        [_order addObject:key];
    }
    [self _bn_trim];
}
- (void)removeObjectForKey:(id)key {
    if (!key) return;
    @synchronized(self) {
        if (CFDictionaryContainsKey(_objects, (__bridge const void *)key)) [self _bn_forget:key];
    }
}
- (void)removeAllObjects {
    @synchronized(self) {
        CFDictionaryRemoveAllValues(_objects);
        CFDictionaryRemoveAllValues(_costs);
        [_order removeAllObjects];
        _totalCost = 0;
    }
}
- (void)_bn_trim {
    for (;;) {
        id key, obj;
        @synchronized(self) {
            NSUInteger n = (NSUInteger)CFDictionaryGetCount(_objects);
            BOOL over = (_countLimit && n > _countLimit) || (_totalCostLimit && _totalCost > _totalCostLimit);
            if (!over || !_order.count) return;
            key = _order.firstObject;
            obj = (__bridge id)CFDictionaryGetValue(_objects, (__bridge const void *)key);
        }
        id<NSCacheDelegate> d = _delegate;
        if ([d respondsToSelector:@selector(cache:willEvictObject:)]) [d cache:self willEvictObject:obj];
        [self removeObjectForKey:key];
    }
}
@end
