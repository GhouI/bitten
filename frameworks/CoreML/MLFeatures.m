/* What models take and give: arrays of numbers in any number of dimensions,
 * and values of one of several types. */
#import <CoreML/CoreML.h>
#include <immintrin.h>
#include <stdlib.h>
#include <string.h>

/* Halves are only stored: every processor macOS 11 ran on converts them. */
__attribute__((target("f16c"))) static float from_half(uint16_t h) { return _cvtsh_ss(h); }
__attribute__((target("f16c"))) static uint16_t to_half(float f) { return (uint16_t)_cvtss_sh(f, _MM_FROUND_TO_NEAREST_INT); }

static size_t width_of(MLMultiArrayDataType type) { return (size_t)(type & 0xffff) / 8; }

@implementation MLMultiArray {
    void (^_deallocator)(void *);
    BOOL _owned;
}
- (instancetype)initWithDataPointer:(void *)pointer shape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)type
                            strides:(NSArray<NSNumber *> *)strides deallocator:(void (^)(void *))deallocator error:(NSError **)error {
    BOOL valid = shape.count && shape.count == strides.count && width_of(type);
    NSInteger count = 1;
    for (NSNumber *n in shape) {
        if (n.integerValue < 0 || __builtin_mul_overflow(count, n.integerValue, &count)) valid = NO;
    }
    if (!valid) {
        if (error) *error = [NSError errorWithDomain:MLModelErrorDomain code:MLModelErrorGeneric
                                            userInfo:@{NSLocalizedDescriptionKey: @"An array cannot have this shape."}];
        return nil;
    }
    if ((self = [super init])) {
        _dataPointer = pointer;
        _shape = [shape copy];
        _strides = [strides copy];
        _dataType = type;
        _count = count;
        _deallocator = [deallocator copy];
    }
    return self;
}
- (instancetype)initWithShape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)type error:(NSError **)error {
    /* the last dimension's numbers are next to each other */
    NSMutableArray *strides = [NSMutableArray array];
    NSInteger step = 1;
    for (NSNumber *n in shape.reverseObjectEnumerator) {
        [strides insertObject:@(step) atIndex:0];
        if (__builtin_mul_overflow(step, n.integerValue, &step)) step = 0;
    }
    if (!(self = [self initWithDataPointer:(void *_Nonnull)NULL shape:shape dataType:type strides:strides deallocator:nil error:error])) return nil;
    _dataPointer = calloc((size_t)(_count ? _count : 1), width_of(type));
    _owned = YES;
    if (_dataPointer) return self;
    if (error) *error = [NSError errorWithDomain:MLModelErrorDomain code:MLModelErrorGeneric
                                        userInfo:@{NSLocalizedDescriptionKey: @"There is no memory for an array of this shape."}];
    return nil;
}
- (void)dealloc {
    if (_owned) free(_dataPointer);
    else if (_deallocator) _deallocator(_dataPointer);
}
/* The bytes from the first number to the last. */
- (NSInteger)_size {
    NSInteger last = 0;
    for (NSUInteger i = 0; i < _shape.count; i++) last += (_shape[i].integerValue - 1) * _strides[i].integerValue;
    return _count ? (last + 1) * (NSInteger)width_of(_dataType) : 0;
}
- (void)getBytesWithHandler:(void (^)(const void *, NSInteger))handler { handler(_dataPointer, [self _size]); }
- (void)getMutableBytesWithHandler:(void (^)(void *, NSInteger, NSArray<NSNumber *> *))handler { handler(_dataPointer, [self _size], _strides); }

- (void *)_at:(NSInteger)offset { return (char *)_dataPointer + offset * (NSInteger)width_of(_dataType); }
- (void *)_atPosition:(NSInteger)position {
    if (position < 0 || position >= _count) [NSException raise:NSRangeException format:@"index %ld is beyond the array's %ld numbers", (long)position, (long)_count];
    NSInteger offset = 0;
    for (NSUInteger i = _shape.count; i--;) {
        NSInteger n = _shape[i].integerValue;
        offset += position % n * _strides[i].integerValue;
        position /= n;
    }
    return [self _at:offset];
}
- (void *)_atKey:(NSArray<NSNumber *> *)key {
    if (key.count != _shape.count) [NSException raise:NSInvalidArgumentException format:@"%lu indices for %lu dimensions", (unsigned long)key.count, (unsigned long)_shape.count];
    NSInteger offset = 0;
    for (NSUInteger i = 0; i < key.count; i++) {
        NSInteger at = key[i].integerValue;
        if (at < 0 || at >= _shape[i].integerValue) [NSException raise:NSRangeException format:@"index %ld is beyond dimension %lu", (long)at, (unsigned long)i];
        offset += at * _strides[i].integerValue;
    }
    return [self _at:offset];
}
- (NSNumber *)_numberAt:(const void *)p {
    switch (_dataType) {
    case MLMultiArrayDataTypeDouble: return @(*(const double *)p);
    case MLMultiArrayDataTypeFloat32: return @(*(const float *)p);
    case MLMultiArrayDataTypeFloat16: return @(from_half(*(const uint16_t *)p));
    case MLMultiArrayDataTypeInt32: return @(*(const int32_t *)p);
    case MLMultiArrayDataTypeInt8: return @(*(const int8_t *)p);
    }
    return nil;
}
- (void)_set:(NSNumber *)n at:(void *)p {
    switch (_dataType) {
    case MLMultiArrayDataTypeDouble: *(double *)p = n.doubleValue; break;
    case MLMultiArrayDataTypeFloat32: *(float *)p = n.floatValue; break;
    case MLMultiArrayDataTypeFloat16: *(uint16_t *)p = to_half(n.floatValue); break;
    case MLMultiArrayDataTypeInt32: *(int32_t *)p = n.intValue; break;
    case MLMultiArrayDataTypeInt8: *(int8_t *)p = n.charValue; break;
    }
}
- (NSNumber *)objectAtIndexedSubscript:(NSInteger)index { return [self _numberAt:[self _atPosition:index]]; }
- (NSNumber *)objectForKeyedSubscript:(NSArray<NSNumber *> *)key { return [self _numberAt:[self _atKey:key]]; }
- (void)setObject:(NSNumber *)n atIndexedSubscript:(NSInteger)index { [self _set:n at:[self _atPosition:index]]; }
- (void)setObject:(NSNumber *)n forKeyedSubscript:(NSArray<NSNumber *> *)key { [self _set:n at:[self _atKey:key]]; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[MLMultiArray class]] || ![[other shape] isEqual:_shape] || [other dataType] != _dataType) return NO;
    for (NSInteger i = 0; i < _count; i++)
        if (![self[i] isEqual:other[i]]) return NO;
    return YES;
}
- (NSUInteger)hash { return _shape.hash; }
@end

@implementation MLFeatureValue {
    id _value;
}
+ (instancetype)_type:(MLFeatureType)type value:(id)value {
    MLFeatureValue *v = [self new];
    v->_type = type;
    v->_value = value;
    return v;
}
+ (instancetype)featureValueWithInt64:(int64_t)value { return [self _type:MLFeatureTypeInt64 value:@(value)]; }
+ (instancetype)featureValueWithDouble:(double)value { return [self _type:MLFeatureTypeDouble value:@(value)]; }
+ (instancetype)featureValueWithString:(NSString *)value { return [self _type:MLFeatureTypeString value:[value copy]]; }
+ (instancetype)featureValueWithMultiArray:(MLMultiArray *)value { return [self _type:MLFeatureTypeMultiArray value:value]; }
+ (instancetype)featureValueWithPixelBuffer:(CVPixelBufferRef)value { return [self _type:MLFeatureTypeImage value:(__bridge id)value]; }
+ (instancetype)undefinedFeatureValueWithType:(MLFeatureType)type { return [self _type:type value:nil]; }
+ (instancetype)featureValueWithDictionary:(NSDictionary *)value error:(NSError **)error {
    /* keys of one kind, integers or strings */
    BOOL strings = [value.allKeys.firstObject isKindOfClass:[NSString class]];
    for (id key in value)
        if (![key isKindOfClass:strings ? [NSString class] : [NSNumber class]] || ![value[key] isKindOfClass:[NSNumber class]]) {
            if (error) *error = [NSError errorWithDomain:MLModelErrorDomain code:MLModelErrorGeneric
                                                userInfo:@{NSLocalizedDescriptionKey: @"A dictionary takes numbers for strings, or for integers."}];
            return nil;
        }
    return [self _type:MLFeatureTypeDictionary value:[value copy]];
}
- (id)_valueOf:(MLFeatureType)type { return _type == type ? _value : nil; }
- (BOOL)isUndefined { return !_value; }
- (int64_t)int64Value { return [[self _valueOf:MLFeatureTypeInt64] longLongValue]; }
- (double)doubleValue { return [[self _valueOf:MLFeatureTypeDouble] doubleValue]; }
- (NSString *)stringValue { return [self _valueOf:MLFeatureTypeString] ?: @""; }
- (MLMultiArray *)multiArrayValue { return [self _valueOf:MLFeatureTypeMultiArray]; }
- (NSDictionary *)dictionaryValue { return [self _valueOf:MLFeatureTypeDictionary] ?: @{}; }
- (CVPixelBufferRef)imageBufferValue { return (__bridge CVPixelBufferRef)[self _valueOf:MLFeatureTypeImage]; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqualToFeatureValue:(MLFeatureValue *)v { return v->_type == _type && (v->_value == _value || [v->_value isEqual:_value]); }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[MLFeatureValue class]] && [self isEqualToFeatureValue:other]; }
- (NSUInteger)hash { return [_value hash] ^ (NSUInteger)_type; }
@end
