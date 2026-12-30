/* NSIndexSet and NSMutableIndexSet: sorted ranges that neither touch nor
 * overlap, so a set of every index from 5 on costs no more than one. */
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

@interface NSIndexSet () {
  @protected
    NSRange *_ranges;
    NSUInteger _used, _room;
}
@end

@implementation NSIndexSet
+ (instancetype)indexSet { return [[self alloc] init]; }
+ (instancetype)indexSetWithIndex:(NSUInteger)value { return [[self alloc] initWithIndex:value]; }
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range { return [[self alloc] initWithIndexesInRange:range]; }
- (instancetype)initWithIndex:(NSUInteger)value { return [self initWithIndexesInRange:NSMakeRange(value, 1)]; }
- (instancetype)initWithIndexesInRange:(NSRange)range {
    if ((self = [self init])) [self _bn_add:range];
    return self;
}
- (instancetype)initWithIndexSet:(NSIndexSet *)other {
    if ((self = [self init]) && other && other->_used) {
        _ranges = malloc(other->_used * sizeof *_ranges);
        memcpy(_ranges, other->_ranges, other->_used * sizeof *_ranges);
        _used = _room = other->_used;
    }
    return self;
}
- (void)dealloc { free(_ranges); }

static void check(NSRange r) {
    if (r.length && (r.location > NSNotFound - 1 || r.length > NSNotFound - r.location))
        [NSException raise:NSRangeException format:@"NSIndexSet range {%lu, %lu} is beyond the largest index",
                     (unsigned long)r.location, (unsigned long)r.length];
}
/* The first range that ends after the index. */
- (NSUInteger)_bn_from:(NSUInteger)index {
    NSUInteger low = 0, high = _used;
    while (low < high) {
        NSUInteger middle = low + (high - low) / 2;
        if (NSMaxRange(_ranges[middle]) > index) high = middle;
        else low = middle + 1;
    }
    return low;
}
/* Put `count` ranges in place of the `old` ones at `at`. */
- (void)_bn_replace:(NSUInteger)old at:(NSUInteger)at with:(const NSRange *)with count:(NSUInteger)count {
    if (_used - old + count > _room) _ranges = realloc(_ranges, (_room = (_used + count) * 2) * sizeof *_ranges);
    memmove(_ranges + at + count, _ranges + at + old, (_used - at - old) * sizeof *_ranges);
    if (count) memcpy(_ranges + at, with, count * sizeof *_ranges);
    _used = _used - old + count;
}
- (void)_bn_add:(NSRange)r {
    check(r);
    if (!r.length) return;
    NSUInteger at = r.location ? [self _bn_from:r.location - 1] : 0, end = NSMaxRange(r), n = 0;
    while (at + n < _used && _ranges[at + n].location <= end) {
        r.location = MIN(r.location, _ranges[at + n].location);
        end = MAX(end, NSMaxRange(_ranges[at + n]));
        n++;
    }
    r.length = end - r.location;
    [self _bn_replace:n at:at with:&r count:1];
}
- (void)_bn_remove:(NSRange)r {
    if (!r.length) return;
    NSUInteger at = [self _bn_from:r.location], end = r.location + r.length, n = 0, kept = 0;
    if (end < r.location) end = NSUIntegerMax;
    NSRange rest[2];
    for (; at + n < _used && _ranges[at + n].location < end; n++) {
        NSRange was = _ranges[at + n];
        if (was.location < r.location) rest[kept++] = NSMakeRange(was.location, r.location - was.location);
        if (NSMaxRange(was) > end) rest[kept++] = NSMakeRange(end, NSMaxRange(was) - end);
    }
    [self _bn_replace:n at:at with:rest count:kept];
}

- (NSUInteger)count {
    NSUInteger n = 0;
    for (NSUInteger i = 0; i < _used; i++) n += _ranges[i].length;
    return n;
}
- (NSUInteger)firstIndex { return _used ? _ranges[0].location : NSNotFound; }
- (NSUInteger)lastIndex { return _used ? NSMaxRange(_ranges[_used - 1]) - 1 : NSNotFound; }
- (BOOL)containsIndex:(NSUInteger)index {
    NSUInteger i = [self _bn_from:index];
    return i < _used && _ranges[i].location <= index;
}
- (BOOL)containsIndexesInRange:(NSRange)r {
    if (!r.length) return NO;
    NSUInteger i = [self _bn_from:r.location];
    return i < _used && _ranges[i].location <= r.location && NSMaxRange(_ranges[i]) - r.location >= r.length;
}
- (BOOL)containsIndexes:(NSIndexSet *)other {
    for (NSUInteger i = 0; other && i < other->_used; i++) if (![self containsIndexesInRange:other->_ranges[i]]) return NO;
    return YES;
}
- (BOOL)intersectsIndexesInRange:(NSRange)r { return [self countOfIndexesInRange:r] > 0; }
- (NSUInteger)countOfIndexesInRange:(NSRange)r {
    NSUInteger n = 0, end = r.location + r.length;
    if (end < r.location) end = NSUIntegerMax;
    for (NSUInteger i = [self _bn_from:r.location]; i < _used && _ranges[i].location < end; i++)
        n += MIN(end, NSMaxRange(_ranges[i])) - MAX(r.location, _ranges[i].location);
    return n;
}
- (NSUInteger)indexGreaterThanOrEqualToIndex:(NSUInteger)index {
    NSUInteger i = [self _bn_from:index];
    return i < _used ? MAX(index, _ranges[i].location) : NSNotFound;
}
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)index {
    return index >= NSNotFound ? NSNotFound : [self indexGreaterThanOrEqualToIndex:index + 1];
}
- (NSUInteger)indexLessThanOrEqualToIndex:(NSUInteger)index {
    NSUInteger i = [self _bn_from:index];
    if (i < _used && _ranges[i].location <= index) return index;
    return i ? NSMaxRange(_ranges[i - 1]) - 1 : NSNotFound;
}
- (NSUInteger)indexLessThanIndex:(NSUInteger)index { return index ? [self indexLessThanOrEqualToIndex:index - 1] : NSNotFound; }
- (NSUInteger)getIndexes:(NSUInteger *)buffer maxCount:(NSUInteger)max inIndexRange:(NSRange *)range {
    NSUInteger from = range ? range->location : 0, end = range ? NSMaxRange(*range) : NSNotFound, n = 0;
    NSUInteger at = [self indexGreaterThanOrEqualToIndex:from];
    for (; n < max && at != NSNotFound && at < end; at = [self indexGreaterThanIndex:at]) buffer[n++] = at;
    if (range) {
        NSUInteger next = n ? buffer[n - 1] + 1 : end;
        if (at == NSNotFound || at >= end) next = end;
        *range = NSMakeRange(next, end - next);
    }
    return n;
}

/* The block may change the set, so each works on a copy. */
- (void)enumerateRangesInRange:(NSRange)r options:(NSEnumerationOptions)options usingBlock:(void (^)(NSRange range, BOOL *stop))block {
    NSIndexSet *all = [[NSIndexSet alloc] initWithIndexSet:self];
    NSUInteger end = r.location + r.length;
    if (end < r.location) end = NSUIntegerMax;
    BOOL stop = NO, back = (options & NSEnumerationReverse) != 0;
    for (NSUInteger k = 0; block && k < all->_used && !stop; k++) {
        NSRange one = all->_ranges[back ? all->_used - 1 - k : k];
        NSUInteger low = MAX(one.location, r.location), high = MIN(NSMaxRange(one), end);
        if (low < high) block(NSMakeRange(low, high - low), &stop);
    }
}
- (void)enumerateRangesWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(NSRange range, BOOL *stop))block {
    [self enumerateRangesInRange:NSMakeRange(0, NSNotFound) options:options usingBlock:block];
}
- (void)enumerateRangesUsingBlock:(void (^)(NSRange range, BOOL *stop))block { [self enumerateRangesWithOptions:0 usingBlock:block]; }
- (void)enumerateIndexesInRange:(NSRange)r options:(NSEnumerationOptions)options usingBlock:(void (^)(NSUInteger idx, BOOL *stop))block {
    if (!block) return;
    BOOL back = (options & NSEnumerationReverse) != 0;
    [self enumerateRangesInRange:r options:options usingBlock:^(NSRange one, BOOL *stop) {
        for (NSUInteger k = 0; k < one.length && !*stop; k++) block(back ? NSMaxRange(one) - 1 - k : one.location + k, stop);
    }];
}
- (void)enumerateIndexesWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(NSUInteger idx, BOOL *stop))block {
    [self enumerateIndexesInRange:NSMakeRange(0, NSNotFound) options:options usingBlock:block];
}
- (void)enumerateIndexesUsingBlock:(void (^)(NSUInteger idx, BOOL *stop))block { [self enumerateIndexesWithOptions:0 usingBlock:block]; }
- (NSUInteger)indexInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test {
    __block NSUInteger found = NSNotFound;
    [self enumerateIndexesInRange:range options:options usingBlock:^(NSUInteger i, BOOL *stop) {
        if (!test(i, stop)) return;
        found = i;
        *stop = YES;
    }];
    return found;
}
- (NSUInteger)indexWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test {
    return [self indexInRange:NSMakeRange(0, NSNotFound) options:options passingTest:test];
}
- (NSUInteger)indexPassingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test { return [self indexWithOptions:0 passingTest:test]; }
- (NSIndexSet *)indexesInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test {
    NSIndexSet *found = [NSIndexSet indexSet];
    [self enumerateIndexesInRange:range options:options usingBlock:^(NSUInteger i, BOOL *stop) {
        if (test(i, stop)) [found _bn_add:NSMakeRange(i, 1)];
    }];
    return found;
}
- (NSIndexSet *)indexesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test {
    return [self indexesInRange:NSMakeRange(0, NSNotFound) options:options passingTest:test];
}
- (NSIndexSet *)indexesPassingTest:(BOOL (^)(NSUInteger idx, BOOL *stop))test { return [self indexesWithOptions:0 passingTest:test]; }

- (id)copyWithZone:(NSZone *)zone { return [[NSIndexSet alloc] initWithIndexSet:self]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableIndexSet alloc] initWithIndexSet:self]; }
- (BOOL)isEqualToIndexSet:(NSIndexSet *)other {
    return other && other->_used == _used && !memcmp(_ranges ?: (void *)"", other->_ranges ?: (void *)"", _used * sizeof *_ranges);
}
- (BOOL)isEqual:(id)other { return other == self || ([other isKindOfClass:[NSIndexSet class]] && [self isEqualToIndexSet:other]); }
- (NSUInteger)hash { return self.count * 31 + (_used ? _ranges[0].location : 0); }
- (NSString *)description {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSUInteger i = 0; i < _used; i++)
        [parts addObject:_ranges[i].length == 1 ? [NSString stringWithFormat:@"%lu", (unsigned long)_ranges[i].location]
                                                : [NSString stringWithFormat:@"%lu-%lu", (unsigned long)_ranges[i].location,
                                                                             (unsigned long)NSMaxRange(_ranges[i]) - 1]];
    if (!_used) return [NSString stringWithFormat:@"<%@: %p>(no indexes)", [self class], (void *)self];
    return [NSString stringWithFormat:@"<%@: %p>[number of indexes: %lu (in %lu ranges), indexes: (%@)]", [self class], (void *)self,
                                      (unsigned long)self.count, (unsigned long)_used, [parts componentsJoinedByString:@" "]];
}

/* As pairs of variable-length numbers, seven bits a byte; a lone range has
 * keys of its own. */
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeInteger:(NSInteger)_used forKey:@"NSRangeCount"];
    if (_used == 1) {
        [coder encodeInteger:(NSInteger)_ranges[0].location forKey:@"NSLocation"];
        [coder encodeInteger:(NSInteger)_ranges[0].length forKey:@"NSLength"];
    } else if (_used) {
        NSMutableData *data = [NSMutableData data];
        for (NSUInteger i = 0; i < 2 * _used; i++) {
            NSUInteger v = i & 1 ? _ranges[i / 2].length : _ranges[i / 2].location;
            do {
                uint8_t byte = (uint8_t)((v & 0x7f) | (v > 0x7f ? 0x80 : 0));
                [data appendBytes:&byte length:1];
            } while (v >>= 7);
        }
        [coder encodeObject:data forKey:@"NSRangeData"];
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [self init])) return nil;
    NSInteger n = [coder decodeIntegerForKey:@"NSRangeCount"];
    if (n == 1) {
        [self _bn_add:NSMakeRange((NSUInteger)[coder decodeIntegerForKey:@"NSLocation"], (NSUInteger)[coder decodeIntegerForKey:@"NSLength"])];
        return self;
    }
    NSData *data = [coder decodeObjectForKey:@"NSRangeData"];
    if (![data isKindOfClass:[NSData class]]) return self;
    const uint8_t *p = data.bytes, *end = p + data.length;
    for (NSInteger i = 0; i < n && p < end; i++) {
        NSUInteger v[2] = {0, 0};
        for (int k = 0; k < 2; k++)
            for (int shift = 0; p < end && shift < 63; shift += 7) {
                v[k] |= (NSUInteger)(*p & 0x7f) << shift;
                if (!(*p++ & 0x80)) break;
            }
        [self _bn_add:NSMakeRange(v[0], v[1])];
    }
    return self;
}
@end

@implementation NSMutableIndexSet
- (void)addIndex:(NSUInteger)index { [self _bn_add:NSMakeRange(index, 1)]; }
- (void)addIndexesInRange:(NSRange)range { [self _bn_add:range]; }
- (void)addIndexes:(NSIndexSet *)other {
    [other enumerateRangesUsingBlock:^(NSRange r, BOOL *stop) { [self _bn_add:r]; }];
}
- (void)removeIndex:(NSUInteger)index { [self _bn_remove:NSMakeRange(index, 1)]; }
- (void)removeIndexesInRange:(NSRange)range { [self _bn_remove:range]; }
- (void)removeIndexes:(NSIndexSet *)other {
    [other enumerateRangesUsingBlock:^(NSRange r, BOOL *stop) { [self _bn_remove:r]; }];
}
- (void)removeAllIndexes { _used = 0; }
/* Moves the indexes from `index` on; to the left, those just below it go. */
- (void)shiftIndexesStartingAtIndex:(NSUInteger)index by:(NSInteger)delta {
    NSIndexSet *was = [self copy];
    NSUInteger from = delta < 0 ? index - MIN(index, (NSUInteger)-delta) : index;
    [self _bn_remove:NSMakeRange(from, NSNotFound - from)];
    [was enumerateRangesInRange:NSMakeRange(index, NSNotFound - index) options:0 usingBlock:^(NSRange r, BOOL *stop) {
        NSUInteger low = r.location, end = NSMaxRange(r);
        if (delta < 0) {
            NSUInteger by = (NSUInteger)-delta;
            low = low > by ? low - by : 0;
            end = end > by ? end - by : 0;
        } else {
            NSUInteger by = (NSUInteger)delta;
            low = low < NSNotFound - by ? low + by : NSNotFound;
            end = end < NSNotFound - by ? end + by : NSNotFound;
        }
        if (low < end) [self _bn_add:NSMakeRange(low, end - low)];
    }];
}
@end
