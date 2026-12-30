/* The difference between two ordered collections: what to remove from one and
 * insert into it to make the other. The shortest such list is found with
 * Myers' O(ND) algorithm. */
#import "FoundationInternal.h"

@implementation NSOrderedCollectionChange
+ (instancetype)changeWithObject:(id)object type:(NSCollectionChangeType)type index:(NSUInteger)index {
    return [[self alloc] initWithObject:object type:type index:index associatedIndex:NSNotFound];
}
+ (instancetype)changeWithObject:(id)object type:(NSCollectionChangeType)type index:(NSUInteger)index associatedIndex:(NSUInteger)associated {
    return [[self alloc] initWithObject:object type:type index:index associatedIndex:associated];
}
- (instancetype)initWithObject:(id)object type:(NSCollectionChangeType)type index:(NSUInteger)index {
    return [self initWithObject:object type:type index:index associatedIndex:NSNotFound];
}
- (instancetype)initWithObject:(id)object type:(NSCollectionChangeType)type index:(NSUInteger)index associatedIndex:(NSUInteger)associated {
    if ((self = [super init])) _object = object, _changeType = type, _index = index, _associatedIndex = associated;
    return self;
}
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSOrderedCollectionChange class]]) return NO;
    NSOrderedCollectionChange *c = other;
    return c->_changeType == _changeType && c->_index == _index && c->_associatedIndex == _associatedIndex &&
        (c->_object == _object || [c->_object isEqual:_object]);
}
- (NSUInteger)hash { return _index * 31 + (NSUInteger)_changeType; }
- (NSString *)description {
    return [NSString stringWithFormat:@"%@ %@ at %lu", _changeType == NSCollectionChangeInsert ? @"insert" : @"remove", _object, (unsigned long)_index];
}
@end

@implementation NSOrderedCollectionDifference {
    NSArray *_insertions, *_removals;
}
- (instancetype)init { return [self initWithChanges:@[]]; }
- (instancetype)initWithChanges:(NSArray *)changes {
    if (!(self = [super init])) return nil;
    NSMutableDictionary *kinds[2] = {[NSMutableDictionary dictionary], [NSMutableDictionary dictionary]};
    for (NSOrderedCollectionChange *c in changes) {
        NSMutableDictionary *kind = kinds[c.changeType == NSCollectionChangeRemove];
        if (kind[@(c.index)])
            [NSException raise:NSInvalidArgumentException format:@"%s: two changes of one kind at index %lu", sel_getName(_cmd), (unsigned long)c.index];
        kind[@(c.index)] = c;
    }
    /* A move is two changes that name each other. */
    for (int i = 0; i < 2; i++)
        for (NSNumber *at in kinds[i]) {
            NSUInteger to = [kinds[i][at] associatedIndex];
            if (to != NSNotFound && [kinds[!i][@(to)] associatedIndex] != at.unsignedIntegerValue)
                [NSException raise:NSInvalidArgumentException format:@"%s: the change at index %@ is half a move", sel_getName(_cmd), at];
        }
    NSArray *sorted[2];
    for (int i = 0; i < 2; i++) sorted[i] = [kinds[i] objectsForKeys:[[kinds[i] allKeys] sortedArrayUsingSelector:@selector(compare:)] notFoundMarker:[NSNull null]];
    _insertions = sorted[0], _removals = sorted[1];
    return self;
}
- (instancetype)initWithInsertIndexes:(NSIndexSet *)inserts insertedObjects:(NSArray *)inserted
                        removeIndexes:(NSIndexSet *)removes removedObjects:(NSArray *)removed additionalChanges:(NSArray *)changes {
    if ((inserted && inserted.count != inserts.count) || (removed && removed.count != removes.count))
        [NSException raise:NSInvalidArgumentException format:@"%s: as many objects as indexes are needed", sel_getName(_cmd)];
    NSMutableArray *all = [NSMutableArray arrayWithArray:changes ?: @[]];
    __block NSUInteger i = 0;
    [inserts enumerateIndexesUsingBlock:^(NSUInteger at, BOOL *stop) {
        [all addObject:[NSOrderedCollectionChange changeWithObject:inserted[i++] type:NSCollectionChangeInsert index:at]];
    }];
    i = 0;
    [removes enumerateIndexesUsingBlock:^(NSUInteger at, BOOL *stop) {
        [all addObject:[NSOrderedCollectionChange changeWithObject:removed[i++] type:NSCollectionChangeRemove index:at]];
    }];
    return [self initWithChanges:all];
}
- (instancetype)initWithInsertIndexes:(NSIndexSet *)inserts insertedObjects:(NSArray *)inserted
                        removeIndexes:(NSIndexSet *)removes removedObjects:(NSArray *)removed {
    return [self initWithInsertIndexes:inserts insertedObjects:inserted removeIndexes:removes removedObjects:removed additionalChanges:@[]];
}
- (NSArray *)insertions { return _insertions; }
- (NSArray *)removals { return _removals; }
- (BOOL)hasChanges { return _insertions.count || _removals.count; }
/* In the order they can be made: removals from the end, then insertions from the start. */
- (NSArray *)_bn_changes { return [_removals.reverseObjectEnumerator.allObjects arrayByAddingObjectsFromArray:_insertions]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)limit {
    NSUInteger removed = _removals.count, all = removed + _insertions.count, n = 0;
    for (; n < limit && state->state < all; state->state++)
        buffer[n++] = state->state < removed ? _removals[removed - 1 - state->state] : _insertions[state->state - removed];
    state->itemsPtr = buffer;
    state->mutationsPtr = &state->extra[0];
    return n;
}
- (NSOrderedCollectionDifference *)differenceByTransformingChangesWithBlock:(NSOrderedCollectionChange *(^)(NSOrderedCollectionChange *))block {
    NSMutableArray *changes = [NSMutableArray array];
    for (NSOrderedCollectionChange *c in self) [changes addObject:block(c)];
    return [[NSOrderedCollectionDifference alloc] initWithChanges:changes];
}
- (instancetype)inverseDifference {
    return (id)[self differenceByTransformingChangesWithBlock:^(NSOrderedCollectionChange *c) {
        return [NSOrderedCollectionChange changeWithObject:c.object type:c.changeType == NSCollectionChangeInsert ? NSCollectionChangeRemove : NSCollectionChangeInsert
                                                     index:c.index associatedIndex:c.associatedIndex];
    }];
}
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSOrderedCollectionDifference class]] && [_insertions isEqual:[other insertions]] &&
                             [_removals isEqual:[other removals]]);
}
- (NSUInteger)hash { return _insertions.count * 31 + _removals.count; }
- (NSString *)description { return [NSString stringWithFormat:@"<%@: %p> %@", [self class], (void *)self, [self _bn_changes]]; }
@end

/* Marks what of `from` goes and what of `to` comes. */
static void shortest(NSArray *from, NSArray *to, BOOL (^equal)(id, id), NSMutableIndexSet *removed, NSMutableIndexSet *inserted) {
    NSInteger start = 0, n = (NSInteger)from.count, m = (NSInteger)to.count;
    while (start < n && start < m && equal(from[start], to[start])) start++;
    while (n > start && m > start && equal(from[n - 1], to[m - 1])) n--, m--;
    n -= start, m -= start;
    NSMutableArray<NSData *> *trace = [NSMutableArray array];
    NSInteger most = n + m, d = 0;
    NSMutableData *furthest = [NSMutableData dataWithLength:(NSUInteger)(2 * most + 3) * sizeof(NSInteger)];
    NSInteger *v = (NSInteger *)furthest.mutableBytes + most + 1; /* how far along `from` each diagonal has come */
    for (BOOL done = NO; !done; d++) {
        [trace addObject:[NSData dataWithBytes:v - d - 1 length:(NSUInteger)(2 * d + 3) * sizeof *v]];
        for (NSInteger k = -d; k <= d; k += 2) {
            NSInteger x = k == -d || (k != d && v[k - 1] < v[k + 1]) ? v[k + 1] : v[k - 1] + 1, y = x - k;
            while (x < n && y < m && x >= 0 && y >= 0 && equal(from[start + x], to[start + y])) x++, y++;
            v[k] = x;
            if (x >= n && y >= m) {
                done = YES;
                break;
            }
        }
    }
    NSInteger x = n, y = m;
    for (d--; d > 0; d--) {
        const NSInteger *was = (const NSInteger *)trace[d].bytes + d + 1;
        NSInteger k = x - y;
        BOOL down = k == -d || (k != d && was[k - 1] < was[k + 1]);
        NSInteger before = down ? was[k + 1] : was[k - 1];
        x = before, y = before - (down ? k + 1 : k - 1);
        if (down) [inserted addIndex:start + y];
        else [removed addIndex:start + x];
    }
}

static NSOrderedCollectionDifference *difference(NSArray *to, NSArray *from, NSOrderedCollectionDifferenceCalculationOptions options, BOOL (^equal)(id, id)) {
    NSMutableIndexSet *removed = [NSMutableIndexSet indexSet], *inserted = [NSMutableIndexSet indexSet];
    shortest(from, to, equal, removed, inserted);
    NSMutableDictionary<NSNumber *, NSNumber *> *cameFrom = [NSMutableDictionary dictionary], *wentTo = [NSMutableDictionary dictionary];
    if (options & NSOrderedCollectionDifferenceCalculationInferMoves) {
        /* An object that goes once and comes once has moved. */
        NSUInteger (^only)(NSIndexSet *, NSArray *, id) = ^NSUInteger(NSIndexSet *indexes, NSArray *list, id object) {
            NSUInteger found = NSNotFound;
            for (NSUInteger i = indexes.firstIndex; i != NSNotFound; i = [indexes indexGreaterThanIndex:i])
                if (equal(list[i], object)) {
                    if (found != NSNotFound) return NSNotFound;
                    found = i;
                }
            return found;
        };
        [removed enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
            NSUInteger j = only(inserted, to, from[i]);
            if (j == NSNotFound || only(removed, from, from[i]) == NSNotFound) return;
            wentTo[@(i)] = @(j), cameFrom[@(j)] = @(i);
        }];
    }
    NSMutableArray *changes = [NSMutableArray array];
    [removed enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        [changes addObject:[NSOrderedCollectionChange changeWithObject:options & NSOrderedCollectionDifferenceCalculationOmitRemovedObjects ? nil : from[i]
                                                                  type:NSCollectionChangeRemove index:i
                                                       associatedIndex:wentTo[@(i)] ? wentTo[@(i)].unsignedIntegerValue : NSNotFound]];
    }];
    [inserted enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        [changes addObject:[NSOrderedCollectionChange changeWithObject:options & NSOrderedCollectionDifferenceCalculationOmitInsertedObjects ? nil : to[i]
                                                                  type:NSCollectionChangeInsert index:i
                                                       associatedIndex:cameFrom[@(i)] ? cameFrom[@(i)].unsignedIntegerValue : NSNotFound]];
    }];
    return [[NSOrderedCollectionDifference alloc] initWithChanges:changes];
}
static BOOL (^const same)(id, id) = ^BOOL(id a, id b) { return a == b || [a isEqual:b]; };

/* nil when the difference is not one of this list's. */
static NSMutableArray *applied(NSArray *list, NSOrderedCollectionDifference *difference) {
    NSMutableArray *made = [list mutableCopy];
    for (NSOrderedCollectionChange *c in difference) {
        if (c.changeType == NSCollectionChangeRemove) {
            if (c.index >= made.count) return nil;
            [made removeObjectAtIndex:c.index];
        } else {
            id object = c.object ?: c.associatedIndex != NSNotFound && c.associatedIndex < list.count ? list[c.associatedIndex] : nil;
            if (!object || c.index > made.count) return nil;
            [made insertObject:object atIndex:c.index];
        }
    }
    return made;
}

@implementation NSArray (BittenDifference)
- (NSOrderedCollectionDifference *)differenceFromArray:(NSArray *)other { return difference(self, other, 0, same); }
- (NSOrderedCollectionDifference *)differenceFromArray:(NSArray *)other withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options {
    return difference(self, other, options, same);
}
- (NSOrderedCollectionDifference *)differenceFromArray:(NSArray *)other withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options
                                  usingEquivalenceTest:(BOOL (^)(id, id))equal {
    return difference(self, other, options, equal);
}
- (NSArray *)arrayByApplyingDifference:(NSOrderedCollectionDifference *)difference { return [applied(self, difference) copy]; }
@end
@implementation NSMutableArray (BittenDifference)
- (void)applyDifference:(NSOrderedCollectionDifference *)difference {
    NSArray *made = applied(self, difference);
    if (!made) [NSException raise:NSInvalidArgumentException format:@"-[NSMutableArray applyDifference:]: the difference is not one of this array's"];
    [self setArray:made];
}
@end
@implementation NSOrderedSet (BittenDifference)
- (NSOrderedCollectionDifference *)differenceFromOrderedSet:(NSOrderedSet *)other { return difference(self.array, other.array, 0, same); }
- (NSOrderedCollectionDifference *)differenceFromOrderedSet:(NSOrderedSet *)other withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options {
    return difference(self.array, other.array, options, same);
}
- (NSOrderedCollectionDifference *)differenceFromOrderedSet:(NSOrderedSet *)other withOptions:(NSOrderedCollectionDifferenceCalculationOptions)options
                                       usingEquivalenceTest:(BOOL (^)(id, id))equal {
    return difference(self.array, other.array, options, equal);
}
- (NSOrderedSet *)orderedSetByApplyingDifference:(NSOrderedCollectionDifference *)difference {
    NSArray *made = applied(self.array, difference);
    return made ? [NSOrderedSet orderedSetWithArray:made] : nil;
}
@end
@implementation NSMutableOrderedSet (BittenDifference)
- (void)applyDifference:(NSOrderedCollectionDifference *)difference {
    NSArray *made = applied(self.array, difference);
    if (!made) [NSException raise:NSInvalidArgumentException format:@"-[NSMutableOrderedSet applyDifference:]: the difference is not one of this set's"];
    [self removeAllObjects];
    [self addObjectsFromArray:made];
}
@end
