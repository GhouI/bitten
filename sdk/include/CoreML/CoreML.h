/* bitten SDK: CoreML: the values models take and give, and the devices that could run them. */
#ifndef BITTEN_COREML_H
#define BITTEN_COREML_H
#import <Foundation/Foundation.h>
#import <CoreVideo/CoreVideo.h>

#pragma clang assume_nonnull begin

extern NSErrorDomain const MLModelErrorDomain;
typedef NS_ENUM(NSInteger, MLModelError) { MLModelErrorGeneric = 0, MLModelErrorFeatureType = 1, MLModelErrorIO = 3 };
typedef NS_ENUM(NSInteger, MLMultiArrayDataType) {
    MLMultiArrayDataTypeDouble = 0x10000 | 64, MLMultiArrayDataTypeFloat32 = 0x10000 | 32, MLMultiArrayDataTypeFloat16 = 0x10000 | 16,
    MLMultiArrayDataTypeInt32 = 0x20000 | 32, MLMultiArrayDataTypeInt8 = 0x20000 | 8,
};
typedef NS_ENUM(NSInteger, MLFeatureType) {
    MLFeatureTypeInvalid = 0, MLFeatureTypeInt64 = 1, MLFeatureTypeDouble = 2, MLFeatureTypeString = 3, MLFeatureTypeImage = 4,
    MLFeatureTypeMultiArray = 5, MLFeatureTypeDictionary = 6, MLFeatureTypeSequence = 7,
};
typedef NS_ENUM(NSInteger, MLComputeUnits) {
    MLComputeUnitsCPUOnly = 0, MLComputeUnitsCPUAndGPU = 1, MLComputeUnitsAll = 2, MLComputeUnitsCPUAndNeuralEngine = 3
};

@interface MLMultiArray : NSObject
- (nullable instancetype)initWithShape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)dataType error:(NSError **)error;
- (nullable instancetype)initWithDataPointer:(void *)dataPointer shape:(NSArray<NSNumber *> *)shape dataType:(MLMultiArrayDataType)dataType
                                     strides:(NSArray<NSNumber *> *)strides deallocator:(nullable void (^)(void *bytes))deallocator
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
@property (readonly) NSDictionary<id, NSNumber *> *dictionaryValue;
@property (nullable, readonly) CVPixelBufferRef imageBufferValue;
+ (instancetype)featureValueWithInt64:(int64_t)value;
+ (instancetype)featureValueWithDouble:(double)value;
+ (instancetype)featureValueWithString:(NSString *)value;
+ (instancetype)featureValueWithMultiArray:(MLMultiArray *)value;
+ (instancetype)featureValueWithPixelBuffer:(CVPixelBufferRef)value;
+ (instancetype)undefinedFeatureValueWithType:(MLFeatureType)type;
+ (nullable instancetype)featureValueWithDictionary:(NSDictionary<id, NSNumber *> *)value error:(NSError **)error;
- (BOOL)isEqualToFeatureValue:(MLFeatureValue *)value;
@end
@protocol MLFeatureProvider <NSObject>
@property (readonly) NSSet<NSString *> *featureNames;
- (nullable MLFeatureValue *)featureValueForName:(NSString *)featureName;
@end

@protocol MLComputeDeviceProtocol <NSObject>
@end
@interface MLModelConfiguration : NSObject <NSCopying>
@property MLComputeUnits computeUnits;
@property (nullable, copy) NSString *modelDisplayName, *functionName;
@property BOOL allowLowPrecisionAccumulationOnGPU;
@property (nullable, strong) id preferredMetalDevice;
@property (nullable, copy) NSDictionary *parameters;
@end
@interface MLPredictionOptions : NSObject
@property BOOL usesCPUOnly;
@property (copy) NSDictionary<NSString *, id> *outputBackings;
@end
@interface MLModel : NSObject
+ (nullable instancetype)modelWithContentsOfURL:(NSURL *)url error:(NSError **)error;
+ (nullable instancetype)modelWithContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration error:(NSError **)error;
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration
        completionHandler:(void (^)(MLModel *_Nullable model, NSError *_Nullable error))handler;
+ (nullable NSURL *)compileModelAtURL:(NSURL *)modelURL error:(NSError **)error;
+ (void)compileModelAtURL:(NSURL *)modelURL completionHandler:(void (^)(NSURL *_Nullable compiledModelURL, NSError *_Nullable error))handler;
@property (class, readonly) NSArray<id<MLComputeDeviceProtocol>> *availableComputeDevices;
@end
@interface MLComputePlan : NSObject
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration
        completionHandler:(void (^)(MLComputePlan *_Nullable plan, NSError *_Nullable error))handler;
@end
@interface MLCPUComputeDevice : NSObject <MLComputeDeviceProtocol>
@end
@interface MLGPUComputeDevice : NSObject <MLComputeDeviceProtocol>
@end
@interface MLNeuralEngineComputeDevice : NSObject <MLComputeDeviceProtocol>
@property (readonly) NSInteger totalCoreCount;
@end

#pragma clang assume_nonnull end
#endif
