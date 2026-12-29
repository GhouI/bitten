/* CoreML: the values models take and give are here, but nothing to run a
 * model with, so loading one fails. */
#ifndef BITTEN_COREML_H
#define BITTEN_COREML_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

extern NSString *const MLModelErrorDomain;
typedef NS_ENUM(NSInteger, MLModelError) { MLModelErrorGeneric = 0 };

typedef NS_ENUM(NSInteger, MLFeatureType) {
    MLFeatureTypeInvalid = 0, MLFeatureTypeInt64, MLFeatureTypeDouble, MLFeatureTypeString, MLFeatureTypeImage,
    MLFeatureTypeMultiArray, MLFeatureTypeDictionary, MLFeatureTypeSequence,
};
typedef NS_ENUM(NSInteger, MLMultiArrayDataType) {
    MLMultiArrayDataTypeDouble = 0x10000 | 64, MLMultiArrayDataTypeFloat32 = 0x10000 | 32, MLMultiArrayDataTypeFloat16 = 0x10000 | 16,
    MLMultiArrayDataTypeInt32 = 0x20000 | 32, MLMultiArrayDataTypeInt8 = 0x20000 | 8,
};
typedef NS_ENUM(NSInteger, MLComputeUnits) {
    MLComputeUnitsCPUOnly = 0, MLComputeUnitsCPUAndGPU, MLComputeUnitsAll, MLComputeUnitsCPUAndNeuralEngine,
};

@interface MLMultiArray : NSObject
- (nullable instancetype)initWithShape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)dataType error:(NSError **)error;
- (nullable instancetype)initWithDataPointer:(void *)dataPointer shape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)dataType
                                     strides:(NSArray<NSNumber *> *)strides deallocator:(void (^_Nullable)(void *bytes))deallocator
                                       error:(NSError **)error;
@property (readonly) void *dataPointer;
@property (readonly) MLMultiArrayDataType dataType;
@property (readonly) NSArray<NSNumber *> *shape, *strides;
@property (readonly) NSInteger count;
- (void)getBytesWithHandler:(void (^)(const void *bytes, NSInteger size))handler;
- (void)getMutableBytesWithHandler:(void (^)(void *mutableBytes, NSInteger size, NSArray<NSNumber *> *strides))handler;
/* by position counted over the shape, or one index for each dimension */
- (NSNumber *)objectAtIndexedSubscript:(NSInteger)index;
- (NSNumber *)objectForKeyedSubscript:(NSArray<NSNumber *> *)key;
- (void)setObject:(NSNumber *)object atIndexedSubscript:(NSInteger)index;
- (void)setObject:(NSNumber *)object forKeyedSubscript:(NSArray<NSNumber *> *)key;
@end

@interface MLFeatureValue : NSObject <NSCopying>
@property (readonly) MLFeatureType type;
@property (readonly, getter=isUndefined) BOOL undefined;
@property (readonly) int64_t int64Value;
@property (readonly) double doubleValue;
@property (readonly, copy) NSString *stringValue;
@property (nullable, readonly) MLMultiArray *multiArrayValue;
@property (readonly) NSDictionary *dictionaryValue;
@property (nullable, readonly) CFTypeRef imageBufferValue;
+ (instancetype)featureValueWithInt64:(int64_t)value;
+ (instancetype)featureValueWithDouble:(double)value;
+ (instancetype)featureValueWithString:(NSString *)value;
+ (instancetype)featureValueWithMultiArray:(MLMultiArray *)value;
+ (instancetype)featureValueWithPixelBuffer:(CFTypeRef)value;
+ (nullable instancetype)featureValueWithDictionary:(NSDictionary<id, NSNumber *> *)value error:(NSError **)error;
+ (instancetype)undefinedFeatureValueWithType:(MLFeatureType)type;
@end

@protocol MLComputeDeviceProtocol <NSObject>
@end
@interface MLCPUComputeDevice : NSObject <MLComputeDeviceProtocol>
@end
@interface MLGPUComputeDevice : NSObject <MLComputeDeviceProtocol>
@end
@interface MLNeuralEngineComputeDevice : NSObject <MLComputeDeviceProtocol>
@end

@interface MLModelConfiguration : NSObject <NSCopying>
@property MLComputeUnits computeUnits;
@property (nullable, copy) NSString *modelDisplayName, *functionName;
@property BOOL allowLowPrecisionAccumulationOnGPU;
@property (nullable) id preferredMetalDevice;
@property (nullable, copy) NSDictionary *parameters;
@end
@interface MLPredictionOptions : NSObject
@property BOOL usesCPUOnly;
@property (copy) NSDictionary<NSString *, id> *outputBackings;
@end

@interface MLModel : NSObject
@property (class, readonly) NSArray<id<MLComputeDeviceProtocol>> *availableComputeDevices;
+ (nullable instancetype)modelWithContentsOfURL:(NSURL *)url error:(NSError **)error;
+ (nullable instancetype)modelWithContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration error:(NSError **)error;
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration
        completionHandler:(void (^)(MLModel *_Nullable model, NSError *_Nullable error))handler;
+ (nullable NSURL *)compileModelAtURL:(NSURL *)url error:(NSError **)error;
+ (void)compileModelAtURL:(NSURL *)url completionHandler:(void (^)(NSURL *_Nullable compiledModelURL, NSError *_Nullable error))handler;
@end
@interface MLComputePlan : NSObject
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration
        completionHandler:(void (^)(MLComputePlan *_Nullable plan, NSError *_Nullable error))handler;
@end

#pragma clang assume_nonnull end
#endif
