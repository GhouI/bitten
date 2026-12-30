/* NSOrderedSet and NSMutableOrderedSet: an array of objects no two of which
 * are equal, with a set beside it to find them by. */
#import "FoundationInternal.h"
#include <stdarg.h>

@interface NSArray (BittenElsewhere)
- (NSArray *)filteredArrayUsingPredicate:(id)predicate;
@end

@implementation NSOrderedSet {
  @package
    NSMutableArray *_items;
    NSMutableSet *_members;
}

+ (instancetype)orderedSet { return [[self alloc] init]; }
+ (instancetype)orderedSetWithObject:(id)object { return [[self alloc] initWithObjects:&object count:1]; }
+ (instancetype)orderedSetWithObjects:(const id[])objects count:(NSUInteger)count { return [[self alloc] initWithObjects:objects count:count]; }
static NSArray *listed(id first, va_list rest) {
    NSMutableArray *all = [NSMutableArray array];
    for (id o = first; o; o = va_arg(rest, id)) [all addObject:o];
    return all;
}
+ (instancetype)orderedSetWithObjects:(id)first, ... {
    va_list rest;
    va_start(rest, first);
    NSArray *all = listed(first, rest);
    va_end(rest);
    return [[self alloc] initWithArray:all];
}
+ (instancetype)orderedSetWithArray:(NSArray *)array { return [[self alloc] initWithArray:array]; }
+ (instancetype)orderedSetWithArray:(NSArray *)array range:(NSRange)range copyItems:(BOOL)copy {
    return [[self alloc] initWithArray:[array subarrayWithRange:range] copyItems:copy];
}
+ (instancetype)orderedSetWithSet:(NSSet *)set { return [[self alloc] initWithSet:set]; }
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)set { return [[self alloc] initWithOrderedSet:set]; }

- (instancetype)init { return [self initWithObjects:NULL count:0]; }
- (instancetype)initWithObjects:(const id[])objects count:(NSUInteger)count {
    if ((self = [super init])) {
        _items = [NSMutableArray new];
        _members = [NSMutableSet new];
        for (NSUInteger i = 0; i < count; i++) [self _bn_insert:objects[i] at:_items.count];
    }
    return self;
}
- (instancetype)initWithObject:(id)object { return [self initWithObjects:&object count:1]; }
- (instancetype)initWithObjects:(id)first, ... {
    va_list rest;
    va_start(rest, first);
    NSArray *all = listed(first, rest);
    va_end(rest);
    return [self initWithArray:all];
}
- (instancetype)initWithArray:(NSArray *)array { return [self initWithArray:array copyItems:NO]; }
- (instancetype)initWithArray:(NSArray *)array copyItems:(BOOL)copy {
    if ((self = [self initWithObjects:NULL count:0]))
        for (id o in array) [self _bn_insert:copy ? [o copy] : o at:_items.count];
    return self;
}
- (instancetype)initWithSet:(NSSet *)set { return [self initWithArray:set.allObjects]; }
- (instancetype)initWithSet:(NSSet *)set copyItems:(BOOL)copy { return [self initWithArray:set.allObjects copyItems:copy]; }
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set { return [self initWithArray:set.array]; }
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set copyItems:(BOOL)copy { return [self initWithArray:set.array copyItems:copy]; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithArray:[coder decodeObjectForKey:@"NS.objects"]]; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeObject:self.array forKey:@"NS.objects"]; }

- (void)_bn_insert:(id)object at:(NSUInteger)index {
    if (!object) [NSException raise:NSInvalidArgumentException format:@"-[%@ insertObject:atIndex:]: object cannot be nil", self.class];
    if ([_members containsObject:object]) return;
    [_items insertObject:object atIndex:index];
    [_members addObject:object];
}

- (NSUInteger)count { return _items.count; }
- (id)objectAtIndex:(NSUInteger)index { return [_items objectAtIndex:index]; }
- (id)objectAtIndexedSubscript:(NSUInteger)index { return [_items objectAtIndex:index]; }
- (NSUInteger)indexOfObject:(id)object { return [self containsObject:object] ? [_items indexOfObject:object] : NSNotFound; }
- (BOOL)containsObject:(id)object { return object && [_members containsObject:object]; }
- (id)firstObject { return _items.firstObject; }
- (id)lastObject { return _items.lastObject; }
- (NSArray *)array { return [_items copy]; }
- (NSSet *)set { return [_members copy]; }
- (NSOrderedSet *)reversedOrderedSet { return [NSOrderedSet orderedSetWithArray:_items.reverseObjectEnumerator.allObjects]; }
- (NSEnumerator *)objectEnumerator { return self.array.objectEnumerator; }
- (NSEnumerator *)reverseObjectEnumerator { return self.array.reverseObjectEnumerator; }
- (void)getObjects:(id __unsafe_unretained[])objects range:(NSRange)range {
    for (NSUInteger i = 0; i < range.length; i++) objects[i] = _items[range.location + i];
}
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes { return [_items objectsAtIndexes:indexes]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)length {
    return [_items countByEnumeratingWithState:state objects:buffer count:length];
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block { [self enumerateObjectsWithOptions:0 usingBlock:block]; }
- (void)enumerateObjectsWithOptions:(NSUInteger)options usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    [self.array enumerateObjectsWithOptions:options usingBlock:block];
}
- (NSUInteger)indexOfObjectPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))test { return [_items indexOfObjectPassingTest:test]; }
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))test { return [_items indexesOfObjectsPassingTest:test]; }
- (NSArray *)sortedArrayUsingComparator:(NSComparisonResult (^)(id, id))compare { return [_items sortedArrayUsingComparator:compare]; }
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors { return [_items sortedArrayUsingDescriptors:descriptors]; }
- (NSOrderedSet *)filteredOrderedSetUsingPredicate:(id)predicate {
    return [NSOrderedSet orderedSetWithArray:[_items filteredArrayUsingPredicate:predicate]];
}

+ (instancetype)orderedSetWithSet:(NSSet *)set copyItems:(BOOL)copy { return [[self alloc] initWithSet:set copyItems:copy]; }
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)set range:(NSRange)range copyItems:(BOOL)copy {
    return [[self alloc] initWithOrderedSet:set range:range copyItems:copy];
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set range:(NSRange)range copyItems:(BOOL)copy {
    return [self initWithArray:[set.array subarrayWithRange:range] copyItems:copy];
}
- (instancetype)initWithArray:(NSArray *)array range:(NSRange)range copyItems:(BOOL)copy {
    return [self initWithArray:[array subarrayWithRange:range] copyItems:copy];
}
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    [self.array enumerateObjectsAtIndexes:indexes options:options usingBlock:block];
}
- (NSUInteger)indexOfObjectWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return [_items indexOfObjectWithOptions:options passingTest:test];
}
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return [_items indexOfObjectAtIndexes:indexes options:options passingTest:test];
}
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return [_items indexesOfObjectsWithOptions:options passingTest:test];
}
- (NSIndexSet *)indexesOfObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return [_items indexesOfObjectsAtIndexes:indexes options:options passingTest:test];
}
- (NSUInteger)indexOfObject:(id)object inSortedRange:(NSRange)range options:(NSBinarySearchingOptions)options usingComparator:(NSComparator)compare {
    return [_items indexOfObject:object inSortedRange:range options:options usingComparator:compare];
}
- (NSArray *)sortedArrayWithOptions:(NSSortOptions)options usingComparator:(NSComparator)compare { return [_items sortedArrayWithOptions:options usingComparator:compare]; }
- (NSString *)descriptionWithLocale:(id)locale { return [_items descriptionWithLocale:locale]; }
- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)level { return [_items descriptionWithLocale:locale indent:level]; }
- (BOOL)intersectsOrderedSet:(NSOrderedSet *)other { return [self intersectsSet:other->_members]; }
- (BOOL)intersectsSet:(NSSet *)set { return set && [_members intersectsSet:set]; }
- (BOOL)isSubsetOfSet:(NSSet *)set { return [_members isSubsetOfSet:set]; }
/* Also in the same order. */
- (BOOL)isSubsetOfOrderedSet:(NSOrderedSet *)other {
    NSUInteger next = 0;
    for (id o in _items) {
        NSUInteger at = [other indexOfObject:o];
        if (at == NSNotFound || at < next) return NO;
        next = at + 1;
    }
    return YES;
}
- (BOOL)isEqualToOrderedSet:(NSOrderedSet *)other { return other && [_items isEqualToArray:other->_items]; }
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:NSOrderedSet.class] && [self isEqualToOrderedSet:other]); }
- (NSUInteger)hash { return _items.count; }
- (NSString *)description { return _items.description; }
- (id)valueForKey:(NSString *)key {
    if ([key hasPrefix:@"@"]) return [_items valueForKey:key];
    return [NSOrderedSet orderedSetWithArray:[_items valueForKey:key]];
}
- (void)setValue:(id)value forKey:(NSString *)key { [_items setValue:value forKey:key]; }

- (id)copyWithZone:(NSZone *)zone { return self.class == NSOrderedSet.class ? self : [[NSOrderedSet alloc] initWithOrderedSet:self]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableOrderedSet alloc] initWithOrderedSet:self]; }
@end

@implementation NSMutableOrderedSet
+ (instancetype)orderedSetWithCapacity:(NSUInteger)capacity { return [[self alloc] init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return [self init]; }
- (void)insertObject:(id)object atIndex:(NSUInteger)index { [self _bn_insert:object at:index]; }
- (void)addObject:(id)object { [self _bn_insert:object at:_items.count]; }
- (void)addObjects:(const id[])objects count:(NSUInteger)count {
    for (NSUInteger i = 0; i < count; i++) [self addObject:objects[i]];
}
- (void)addObjectsFromArray:(NSArray *)array {
    for (id o in [array copy]) [self addObject:o];
}
- (void)insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    __block NSUInteger i = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger at, BOOL *stop) { [self insertObject:objects[i++] atIndex:MIN(at, self->_items.count)]; }];
}
- (void)removeObjectAtIndex:(NSUInteger)index {
    id object = [_items objectAtIndex:index];
    [_members removeObject:object];
    [_items removeObjectAtIndex:index];
}
- (void)removeObject:(id)object {
    NSUInteger at = [self indexOfObject:object];
    if (at != NSNotFound) [self removeObjectAtIndex:at];
}
- (void)removeAllObjects {
    [_items removeAllObjects];
    [_members removeAllObjects];
}
- (void)removeObjectsInArray:(NSArray *)array {
    for (id o in [array copy]) [self removeObject:o];
}
- (void)removeObjectsInRange:(NSRange)range { [self removeObjectsInArray:[_items subarrayWithRange:range]]; }
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes { [self removeObjectsInArray:[_items objectsAtIndexes:indexes]]; }
/* An object already elsewhere in the set stays where it is. */
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    NSUInteger at = [self indexOfObject:object];
    if (at != NSNotFound && at != index) return;
    [self removeObjectAtIndex:index];
    [self insertObject:object atIndex:index];
}
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    if (indexes.count != objects.count)
        [NSException raise:NSInvalidArgumentException format:@"-[NSMutableOrderedSet replaceObjectsAtIndexes:withObjects:]: %lu objects for %lu indexes",
                                                             objects.count, indexes.count];
    __block NSUInteger i = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger at, BOOL *stop) { [self replaceObjectAtIndex:at withObject:objects[i++]]; }];
}
- (void)replaceObjectsInRange:(NSRange)range withObjects:(const id[])objects count:(NSUInteger)count {
    NSArray *new = [NSArray arrayWithObjects:objects count:count];
    [self removeObjectsInRange:range];
    NSUInteger at = range.location;
    for (id o in new)
        if (![self containsObject:o]) [self insertObject:o atIndex:at++];
}
- (void)sortWithOptions:(NSSortOptions)options usingComparator:(NSComparator)compare { [_items sortWithOptions:options usingComparator:compare]; }
- (void)sortRange:(NSRange)range options:(NSSortOptions)options usingComparator:(NSComparator)compare {
    NSArray *part = [[_items subarrayWithRange:range] sortedArrayWithOptions:options usingComparator:compare];
    for (NSUInteger i = 0; i < part.count; i++) [_items replaceObjectAtIndex:range.location + i withObject:part[i]];
}
- (void)setObject:(id)object atIndex:(NSUInteger)index {
    if (index == _items.count) [self addObject:object];
    else [self replaceObjectAtIndex:index withObject:object];
}
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index { [self setObject:object atIndex:index]; }
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b { [_items exchangeObjectAtIndex:a withObjectAtIndex:b]; }
- (void)moveObjectsAtIndexes:(NSIndexSet *)indexes toIndex:(NSUInteger)index {
    NSArray *moved = [_items objectsAtIndexes:indexes];
    [_items removeObjectsAtIndexes:indexes];
    for (id o in moved) [_items insertObject:o atIndex:index++];
}
- (void)_bn_keep:(BOOL (^)(id))keep {
    for (id o in [_items copy])
        if (!keep(o)) [self removeObject:o];
}
- (void)intersectSet:(NSSet *)set { [self _bn_keep:^(id o) { return [set containsObject:o]; }]; }
- (void)minusSet:(NSSet *)set { [self _bn_keep:^(id o) { return (BOOL)![set containsObject:o]; }]; }
- (void)unionSet:(NSSet *)set { [self addObjectsFromArray:set.allObjects]; }
- (void)intersectOrderedSet:(NSOrderedSet *)other { [self intersectSet:other.set]; }
- (void)minusOrderedSet:(NSOrderedSet *)other { [self minusSet:other.set]; }
- (void)unionOrderedSet:(NSOrderedSet *)other { [self addObjectsFromArray:other.array]; }
- (void)filterUsingPredicate:(id)predicate {
    NSSet *left = [NSSet setWithArray:[_items filteredArrayUsingPredicate:predicate]];
    [self intersectSet:left];
}
- (void)sortUsingComparator:(NSComparisonResult (^)(id, id))compare { [_items sortUsingComparator:compare]; }
- (void)sortUsingDescriptors:(NSArray *)descriptors { [_items setArray:[_items sortedArrayUsingDescriptors:descriptors]]; }
@end

