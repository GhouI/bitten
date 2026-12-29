/* CoreML's values: arrays of numbers in several dimensions, and what a
 * model's inputs and outputs can be. */
#import <CoreML/CoreML.h>
#include <stdlib.h>

@implementation MLMultiArray {
    void (^_deallocator)(void *);
}
static size_t size_of(MLMultiArrayDataType type) {
    return type == MLMultiArrayDataTypeDouble ? 8 : type == MLMultiArrayDataTypeFloat32 || type == MLMultiArrayDataTypeInt32 ? 4 : 0;
}
static BOOL refuse(NSError **error, NSString *why) {
    if (error) *error = [NSError errorWithDomain:MLModelErrorDomain code:MLModelErrorGeneric userInfo:@{NSLocalizedDescriptionKey : why}];
    return NO;
}
- (instancetype)initWithShape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)type error:(NSError **)error {
    NSInteger count = 1;
    NSMutableArray *strides = [NSMutableArray array];
    for (NSNumber *n in shape.reverseObjectEnumerator) { /* the last dimension is the closest together */
        [strides insertObject:@(count) atIndex:0];
        if (n.integerValue < 0 || __builtin_mul_overflow(count, n.integerValue, &count)) {
            refuse(error, @"The shape is not one an array can have.");
            return nil;
        }
    }
    size_t each = size_of(type);
    void *data = each ? calloc(MAX(count, 1), each) : NULL;
    if (!data) {
        refuse(error, each ? @"There is not enough memory for the array." : @"The data type is unknown.");
        return nil;
    }
    return [self initWithDataPointer:data shape:shape dataType:type strides:strides deallocator:^(void *p) { free(p); } error:error];
}
- (instancetype)initWithDataPointer:(void *)data shape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)type
                            strides:(NSArray<NSNumber *> *)strides deallocator:(void (^)(void *))deallocator error:(NSError **)error {
    if (!size_of(type) || shape.count != strides.count) {
        refuse(error, @"The shape and the strides do not describe an array.");
        return nil;
    }
    if ((self = [super init])) {
        _dataPointer = data;
        _dataType = type;
        _shape = [shape copy];
        _strides = [strides copy];
        _count = 1;
        for (NSNumber *n in shape) _count *= n.integerValue;
        _deallocator = [deallocator copy];
    }
    return self;
}
- (void)dealloc {
    if (_deallocator) _deallocator(_dataPointer);
}
/* The bytes from the first element to the last, gaps included. */
- (NSInteger)size {
    if (!_count) return 0;
    NSInteger last = 0;
    for (NSUInteger i = 0; i < _shape.count; i++) last += (_shape[i].integerValue - 1) * _strides[i].integerValue;
    return (last + 1) * (NSInteger)size_of(_dataType);
}
- (void)getBytesWithHandler:(void (^)(const void *, NSInteger))handler { handler(_dataPointer, self.size); }
- (void)getMutableBytesWithHandler:(void (^)(void *, NSInteger, NSArray<NSNumber *> *))handler { handler(_dataPointer, self.size, _strides); }
- (void *)at:(NSArray<NSNumber *> *)key {
    if (key.count != _shape.count) [NSException raise:NSInvalidArgumentException format:@"The key has %lu dimensions, the array %lu", key.count, _shape.count];
    NSInteger offset = 0;
    for (NSUInteger i = 0; i < key.count; i++) {
        NSInteger n = key[i].integerValue;
        if (n < 0 || n >= _shape[i].integerValue) [NSException raise:NSRangeException format:@"Index %ld is outside dimension %lu", (long)n, i];
        offset += n * _strides[i].integerValue;
    }
    return (char *)_dataPointer + offset * (NSInteger)size_of(_dataType);
}
/* The element at a place in row order. */
- (NSArray<NSNumber *> *)keyOf:(NSInteger)index {
    if (index < 0 || index >= _count) [NSException raise:NSRangeException format:@"Index %ld is outside the array's %ld", (long)index, (long)_count];
    NSMutableArray *key = [NSMutableArray array];
    for (NSNumber *n in _shape.reverseObjectEnumerator) {
        [key insertObject:@(index % n.integerValue) atIndex:0];
        index /= n.integerValue;
    }
    return key;
}
- (NSNumber *)objectForKeyedSubscript:(NSArray<NSNumber *> *)key {
    void *p = [self at:key];
    return _dataType == MLMultiArrayDataTypeDouble ? @(*(double *)p) : _dataType == MLMultiArrayDataTypeFloat32 ? @(*(float *)p) : @(*(int32_t *)p);
}
- (void)setObject:(NSNumber *)n forKeyedSubscript:(NSArray<NSNumber *> *)key {
    void *p = [self at:key];
    if (_dataType == MLMultiArrayDataTypeDouble) *(double *)p = n.doubleValue;
    else if (_dataType == MLMultiArrayDataTypeFloat32) *(float *)p = n.floatValue;
    else *(int32_t *)p = n.intValue;
}
- (NSNumber *)objectAtIndexedSubscript:(NSInteger)index { return self[[self keyOf:index]]; }
- (void)setObject:(NSNumber *)n atIndexedSubscript:(NSInteger)index { self[[self keyOf:index]] = n; }
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[MLMultiArray class]] || ![[o shape] isEqual:_shape] || [o dataType] != _dataType) return NO;
    for (NSInteger i = 0; i < _count; i++)
        if (![self[i] isEqual:o[i]]) return NO;
    return YES;
}
- (NSUInteger)hash { return _shape.hash; }
@end

@implementation MLFeatureValue {
    id _value; /* nil when undefined */
}
+ (instancetype)value:(id)value type:(MLFeatureType)type {
    MLFeatureValue *v = [self new];
    v->_value = value;
    v->_type = type;
    return v;
}
+ (instancetype)featureValueWithInt64:(int64_t)n { return [self value:@(n) type:MLFeatureTypeInt64]; }
+ (instancetype)featureValueWithDouble:(double)n { return [self value:@(n) type:MLFeatureTypeDouble]; }
+ (instancetype)featureValueWithString:(NSString *)s { return [self value:[s copy] type:MLFeatureTypeString]; }
+ (instancetype)featureValueWithMultiArray:(MLMultiArray *)a { return [self value:a type:MLFeatureTypeMultiArray]; }
+ (instancetype)featureValueWithPixelBuffer:(CVPixelBufferRef)b { return [self value:(__bridge id)b type:MLFeatureTypeImage]; }
+ (instancetype)undefinedFeatureValueWithType:(MLFeatureType)type { return [self value:nil type:type]; }
+ (instancetype)featureValueWithDictionary:(NSDictionary<id, NSNumber *> *)d error:(NSError **)error {
    for (id key in d)
        if (![d[key] isKindOfClass:[NSNumber class]] || !([key isKindOfClass:[NSString class]] || [key isKindOfClass:[NSNumber class]])) {
            refuse(error, @"A dictionary feature maps strings or integers to numbers.");
            return nil;
        }
    return [self value:[d copy] type:MLFeatureTypeDictionary];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isUndefined { return !_value; }
- (id)as:(MLFeatureType)type { return _type == type ? _value : nil; }
- (int64_t)int64Value { return [[self as:MLFeatureTypeInt64] longLongValue]; }
- (double)doubleValue { return [[self as:MLFeatureTypeDouble] doubleValue]; }
- (NSString *)stringValue { return [self as:MLFeatureTypeString] ?: @""; }
- (MLMultiArray *)multiArrayValue { return [self as:MLFeatureTypeMultiArray]; }
- (NSDictionary<id, NSNumber *> *)dictionaryValue { return [self as:MLFeatureTypeDictionary] ?: @{}; }
- (CVPixelBufferRef)imageBufferValue { return (__bridge CVPixelBufferRef)[self as:MLFeatureTypeImage]; }
- (BOOL)isEqualToFeatureValue:(MLFeatureValue *)v { return v->_type == _type && (v->_value == _value || [v->_value isEqual:_value]); }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[MLFeatureValue class]] && [self isEqualToFeatureValue:o]; }
- (NSUInteger)hash { return [_value hash]; }
@end
