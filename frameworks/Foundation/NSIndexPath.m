#import "FoundationInternal.h"

@implementation NSIndexPath {
    NSUInteger *_indexes;
    NSUInteger _length;
}

+ (BOOL)supportsSecureCoding { return YES; }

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
    if (length > SIZE_MAX / sizeof(NSUInteger) || (length > 0 && !indexes))
        BNRaise("NSInvalidArgumentException", "-[NSIndexPath initWithIndexes:length:]: invalid indexes or length %lu",
                (unsigned long)length);
    if ((self = [super init])) {
        _length = length;
        if (length > 0) {
            _indexes = malloc(length * sizeof(NSUInteger));
            if (!_indexes)
                BNRaise("NSMallocException", "-[NSIndexPath initWithIndexes:length:]: out of memory");
            memcpy(_indexes, indexes, length * sizeof(NSUInteger));
        }
    }
    return self;
}

- (void)dealloc {
    free(_indexes);
}

- (NSUInteger)length {
    return _length;
}

- (NSUInteger)indexAtPosition:(NSUInteger)position {
    return position < _length ? _indexes[position] : NSNotFound;
}

- (void)getIndexes:(NSUInteger *)indexes {
    [self getIndexes:indexes range:NSMakeRange(0, _length)];
}

- (void)getIndexes:(NSUInteger *)indexes range:(NSRange)positionRange {
    if (positionRange.location > _length || positionRange.length > _length - positionRange.location)
        BNRaise("NSRangeException", "-[NSIndexPath getIndexes:range:]: range {%lu, %lu} beyond bounds [0 .. %lu]",
                (unsigned long)positionRange.location, (unsigned long)positionRange.length, (unsigned long)_length);
    if (positionRange.length == 0) return;
    if (!indexes)
        BNRaise("NSInvalidArgumentException", "-[NSIndexPath getIndexes:range:]: NULL output buffer");
    memcpy(indexes, _indexes + positionRange.location, positionRange.length * sizeof(NSUInteger));
}

- (NSIndexPath *)indexPathByAddingIndex:(NSUInteger)index {
    if (_length >= SIZE_MAX / sizeof(NSUInteger) - 1)
        BNRaise("NSRangeException", "-[NSIndexPath indexPathByAddingIndex:]: length overflow");
    NSUInteger n = _length + 1;
    NSUInteger stack[16];
    NSUInteger *buf = n <= 16 ? stack : malloc(n * sizeof(NSUInteger));
    if (!buf) BNRaise("NSMallocException", "-[NSIndexPath indexPathByAddingIndex:]: out of memory");
    if (_length > 0) memcpy(buf, _indexes, _length * sizeof(NSUInteger));
    buf[_length] = index;
    NSIndexPath *result = [[[self class] alloc] initWithIndexes:buf length:n];
    if (buf != stack) free(buf);
    return result;
}

- (NSIndexPath *)indexPathByRemovingLastIndex {
    if (_length == 0) return self;
    return [[[self class] alloc] initWithIndexes:_length > 1 ? _indexes : NULL length:_length - 1];
}

- (NSComparisonResult)compare:(NSIndexPath *)other {
    if (self == other) return NSOrderedSame;
    if (!other) return NSOrderedDescending;
    if (![other isKindOfClass:[NSIndexPath class]])
        BNRaise("NSInvalidArgumentException", "-[NSIndexPath compare:]: unable to compare with %s",
                object_getClassName(other));
    NSUInteger na = _length, nb = other.length;
    NSUInteger n = na < nb ? na : nb;
    for (NSUInteger i = 0; i < n; i++) {
        NSUInteger a = _indexes[i], b = [other indexAtPosition:i];
        if (a < b) return NSOrderedAscending;
        if (a > b) return NSOrderedDescending;
    }
    return na < nb ? NSOrderedAscending : na > nb ? NSOrderedDescending : NSOrderedSame;
}

- (BOOL)isEqual:(id)other {
    if (self == other) return YES;
    if (![other isKindOfClass:[NSIndexPath class]]) return NO;
    return [self compare:other] == NSOrderedSame;
}

- (NSUInteger)hash {
    NSUInteger h = 5381u ^ _length;
    for (NSUInteger i = 0; i < _length; i++) h = (h * 33u) ^ _indexes[i];
    return h;
}

- (id)copyWithZone:(NSZone *)zone {
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    if (![coder allowsKeyedCoding]) return;
    [coder encodeInteger:(NSInteger)_length forKey:@"NSIndexPathLength"];
    if (_length == 1) {
        [coder encodeInteger:(NSInteger)_indexes[0] forKey:@"NSIndexPathValue"];
    } else if (_length > 1) {
        [coder encodeBytes:(const uint8_t *)_indexes length:_length * sizeof(NSUInteger) forKey:@"NSIndexPathData"];
    }
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if (![coder allowsKeyedCoding]) return [self init];
    NSInteger rawLen = [coder decodeIntegerForKey:@"NSIndexPathLength"];
    if (rawLen < 0) return nil;
    NSUInteger len = (NSUInteger)rawLen;
    if (len == 0) return [self initWithIndexes:NULL length:0];
    if (len == 1 && [coder containsValueForKey:@"NSIndexPathValue"]) {
        NSUInteger v = (NSUInteger)[coder decodeIntegerForKey:@"NSIndexPathValue"];
        return [self initWithIndex:v];
    }
    NSUInteger byteLen = 0;
    const uint8_t *bytes = [coder decodeBytesForKey:@"NSIndexPathData" returnedLength:&byteLen];
    if (!bytes) {
        NSData *d = [coder decodeObjectOfClass:[NSData class] forKey:@"NSIndexPathData"];
        bytes = d.bytes;
        byteLen = d.length;
    }
    if (len > SIZE_MAX / sizeof(NSUInteger) || !bytes || byteLen != len * sizeof(NSUInteger))
        return nil;
    NSUInteger stack[16];
    NSUInteger *tmp = len <= 16 ? stack : malloc(byteLen);
    if (!tmp) return nil;
    memcpy(tmp, bytes, byteLen);
    self = [self initWithIndexes:tmp length:len];
    if (tmp != stack) free(tmp);
    return self;
}

- (NSString *)description {
    NSMutableString *path = [NSMutableString string];
    for (NSUInteger i = 0; i < _length; i++) {
        if (i > 0) [path appendString:@" - "];
        [path appendFormat:@"%lu", (unsigned long)_indexes[i]];
    }
    return [NSString stringWithFormat:@"<%s: %p> {length = %lu, path = %@}",
            object_getClassName(self), self, (unsigned long)_length, path];
}

@end
