/* NSPointerArray: an array that may hold nil and is as long as it is told to
 * be. Strong and weak elements are objects; others are kept as they are. */
#import <Foundation/Foundation.h>
#include <stdlib.h>

enum { Strong = 0, Opaque = 2, Weak = 5, MemoryMask = 0xff };

@interface BNPointerSlot : NSObject {
  @public
    id _strong;
    __weak id _weak;
    void *_raw;
}
@end
@implementation BNPointerSlot
@end

@interface NSPointerArray : NSObject <NSCopying>
@property (nonatomic) NSUInteger count;
@end
@implementation NSPointerArray {
    NSMutableArray *_slots; /* BNPointerSlot, or NSNull for nil */
    NSUInteger _options;
}
+ (NSPointerArray *)strongObjectsPointerArray { return [[self alloc] initWithOptions:Strong]; }
+ (NSPointerArray *)weakObjectsPointerArray { return [[self alloc] initWithOptions:Weak]; }
+ (NSPointerArray *)pointerArrayWithOptions:(NSUInteger)options { return [[self alloc] initWithOptions:options]; }
- (instancetype)init { return [self initWithOptions:Strong]; }
- (instancetype)initWithOptions:(NSUInteger)options {
    if ((self = [super init])) {
        _slots = [NSMutableArray array];
        _options = options;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSPointerArray *copy = [[NSPointerArray alloc] initWithOptions:_options];
    for (NSUInteger i = 0; i < self.count; i++) [copy addPointer:[self pointerAtIndex:i]];
    return copy;
}
- (id)_bn_slot:(void *)pointer {
    if (!pointer) return [NSNull null];
    BNPointerSlot *slot = [BNPointerSlot new];
    NSUInteger memory = _options & MemoryMask;
    if (memory == Strong) slot->_strong = (__bridge id)pointer;
    else if (memory == Weak) slot->_weak = (__bridge id)pointer;
    else slot->_raw = pointer;
    return slot;
}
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
    BNPointerSlot *slot = _slots[index];
    if ((id)slot == [NSNull null]) return NULL;
    NSUInteger memory = _options & MemoryMask;
    return memory == Strong ? (__bridge void *)slot->_strong : memory == Weak ? (__bridge void *)slot->_weak : slot->_raw;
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
