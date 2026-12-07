#import "FoundationInternal.h"
#include <objc/message.h>

/* Enumerators walk a snapshot array. */
@interface BNArrayEnumerator : NSEnumerator {
  @public
    NSArray *_items;
    NSUInteger _next;
    BOOL _reverse;
}
@end

@implementation NSEnumerator
- (id)nextObject { return nil; }
- (NSArray *)allObjects {
    NSMutableArray *rest = [NSMutableArray array];
    for (id o; (o = [self nextObject]);) [rest addObject:o];
    return rest;
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)len {
    id o = [self nextObject];
    if (!o) return 0;
    id __autoreleasing keep = o;
    buffer[0] = keep;
    state->state = 1;
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return 1;
}
@end

@implementation BNArrayEnumerator
- (id)nextObject {
    NSUInteger n = _items.count;
    if (_next >= n) return nil;
    NSUInteger i = _next++;
    return [_items objectAtIndex:_reverse ? n - 1 - i : i];
}
@end

static NSEnumerator *enumerator_over(NSArray *items, BOOL reverse) {
    BNArrayEnumerator *e = [BNArrayEnumerator new];
    e->_items = [items copy];
    e->_reverse = reverse;
    return e;
}

@implementation NSArray (Enumerators)
- (NSEnumerator *)objectEnumerator { return enumerator_over(self, NO); }
- (NSEnumerator *)reverseObjectEnumerator { return enumerator_over(self, YES); }
- (NSUInteger)indexOfObjectPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))predicate {
    return [self indexOfObjectWithOptions:0 passingTest:predicate];
}
- (NSUInteger)indexOfObjectWithOptions:(NSUInteger)opts passingTest:(BOOL (^)(id, NSUInteger, BOOL *))predicate {
    BOOL stop = NO;
    NSUInteger n = self.count;
    BOOL rev = (opts & 2u) != 0;
    for (NSUInteger k = 0; k < n && !stop; k++) {
        NSUInteger i = rev ? (n - 1 - k) : k;
        if (predicate([self objectAtIndex:i], i, &stop)) return i;
    }
    return NSNotFound;
}
- (id)indexesOfObjectsPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))predicate {
    return [self indexesOfObjectsWithOptions:0 passingTest:predicate];
}
- (id)indexesOfObjectsWithOptions:(NSUInteger)opts passingTest:(BOOL (^)(id, NSUInteger, BOOL *))predicate {
    Class mcls = NSClassFromString(@"NSMutableIndexSet");
    id out = mcls ? ((id (*)(id, SEL))objc_msgSend)(mcls, @selector(indexSet)) : nil;
    if (!out) return nil;
    BOOL stop = NO;
    NSUInteger n = self.count;
    BOOL rev = (opts & 2u) != 0;
    for (NSUInteger k = 0; k < n && !stop; k++) {
        NSUInteger i = rev ? (n - 1 - k) : k;
        if (predicate([self objectAtIndex:i], i, &stop))
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(out, @selector(addIndex:), i);
    }
    return out;
}
- (id)indexesOfObjectsAtIndexes:(id)s options:(NSUInteger)opts passingTest:(BOOL (^)(id, NSUInteger, BOOL *))predicate {
    Class mcls = NSClassFromString(@"NSMutableIndexSet");
    id out = mcls ? ((id (*)(id, SEL))objc_msgSend)(mcls, @selector(indexSet)) : nil;
    if (!out || !s) return out;
    NSUInteger n = self.count;
    BOOL stop = NO;
    (void)opts;
    NSUInteger cur = ((NSUInteger (*)(id, SEL))objc_msgSend)(s, @selector(firstIndex));
    while (cur != NSNotFound && !stop) {
        if (cur < n && predicate([self objectAtIndex:cur], cur, &stop))
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(out, @selector(addIndex:), cur);
        cur = ((NSUInteger (*)(id, SEL, NSUInteger))objc_msgSend)(s, @selector(indexGreaterThanIndex:), cur);
    }
    return out;
}
- (NSArray *)objectsAtIndexes:(id)indexes {
    NSMutableArray *res = [NSMutableArray array];
    if (!indexes) return res;
    NSUInteger n = self.count;
    NSUInteger cur = ((NSUInteger (*)(id, SEL))objc_msgSend)(indexes, @selector(firstIndex));
    while (cur != NSNotFound) {
        if (cur < n) [res addObject:[self objectAtIndex:cur]];
        cur = ((NSUInteger (*)(id, SEL, NSUInteger))objc_msgSend)(indexes, @selector(indexGreaterThanIndex:), cur);
    }
    return res;
}
- (void)enumerateObjectsWithOptions:(NSUInteger)opts usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    BOOL stop = NO;
    NSUInteger n = self.count;
    BOOL rev = (opts & 2u) != 0;
    for (NSUInteger k = 0; k < n && !stop; k++) {
        NSUInteger i = rev ? (n - 1 - k) : k;
        block([self objectAtIndex:i], i, &stop);
    }
}
@end

@implementation NSDictionary (Enumerators)
- (NSEnumerator *)keyEnumerator { return enumerator_over(self.allKeys, NO); }
- (NSEnumerator *)objectEnumerator { return enumerator_over(self.allValues, NO); }
- (NSArray *)allKeysForObject:(id)object {
    NSMutableArray *keys = [NSMutableArray array];
    for (id key in self) if ([[self objectForKey:key] isEqual:object]) [keys addObject:key];
    return keys;
}
@end
