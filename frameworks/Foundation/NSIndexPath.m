#import <Foundation/Foundation.h>

@implementation NSIndexPath {
    NSData *_nodes;
}

+ (instancetype)indexPathWithIndex:(NSUInteger)index {
    return [[self alloc] initWithIndex:index];
}
+ (instancetype)indexPathWithIndexes:(const NSUInteger *)indexes length:(NSUInteger)length {
    return [[self alloc] initWithIndexes:indexes length:length];
}
- (instancetype)init {
    return [self initWithIndexes:NULL length:0];
}
- (instancetype)initWithIndex:(NSUInteger)index {
    return [self initWithIndexes:&index length:1];
}
- (instancetype)initWithIndexes:(const NSUInteger *)indexes length:(NSUInteger)length {
    if (length > NSUIntegerMax / sizeof(NSUInteger) || (length && !indexes)) {
        [NSException raise:NSInvalidArgumentException format:@"invalid NSIndexPath indexes"];
        return nil;
    }
    if ((self = [super init])) {
        _nodes = [[NSData alloc] initWithBytes:indexes length:length * sizeof(NSUInteger)];
        if (!_nodes) return nil;
    }
    return self;
}
- (NSUInteger)length {
    return _nodes.length / sizeof(NSUInteger);
}
- (NSUInteger)indexAtPosition:(NSUInteger)position {
    if (position >= self.length) return NSNotFound;
    return ((const NSUInteger *)_nodes.bytes)[position];
}
- (void)getIndexes:(NSUInteger *)indexes {
    [self getIndexes:indexes range:NSMakeRange(0, self.length)];
}
- (void)getIndexes:(NSUInteger *)indexes range:(NSRange)range {
    NSUInteger n = self.length;
    if (range.location > n || range.length > n - range.location) {
        [NSException raise:NSRangeException format:@"NSIndexPath range outside path"];
        return;
    }
    if (range.length)
        [_nodes getBytes:indexes range:NSMakeRange(range.location * sizeof(NSUInteger),
                                                   range.length * sizeof(NSUInteger))];
}
- (NSIndexPath *)indexPathByAddingIndex:(NSUInteger)index {
    NSMutableData *nodes = [_nodes mutableCopy];
    [nodes appendBytes:&index length:sizeof index];
    return [[NSIndexPath alloc] initWithIndexes:nodes.bytes length:nodes.length / sizeof index];
}
- (NSIndexPath *)indexPathByRemovingLastIndex {
    NSUInteger n = self.length;
    return n ? [[NSIndexPath alloc] initWithIndexes:_nodes.bytes length:n - 1] : self;
}
- (NSComparisonResult)compare:(NSIndexPath *)other {
    NSUInteger na = self.length, nb = other.length;
    for (NSUInteger i = 0; i < na && i < nb; i++) {
        NSUInteger a = [self indexAtPosition:i], b = [other indexAtPosition:i];
        if (a < b) return NSOrderedAscending;
        if (a > b) return NSOrderedDescending;
    }
    return na < nb ? NSOrderedAscending : na > nb ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqual:(id)other {
    return self == other || ([other isKindOfClass:[NSIndexPath class]] &&
                            [self compare:other] == NSOrderedSame);
}
- (NSUInteger)hash {
    NSUInteger h = 5381;
    for (NSUInteger i = 0; i < self.length; i++) h = (h * 33u) ^ [self indexAtPosition:i];
    return h;
}
- (id)copyWithZone:(NSZone *)zone {
    return self;
}

@end
