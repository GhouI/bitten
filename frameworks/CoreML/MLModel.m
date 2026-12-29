/* Models, of which none can be loaded: there is nothing here that runs one.
 * Programs that offer machine learning as a choice (browsers do) hear so
 * from the error, and that a CPU is the only device. */
#import <CoreML/CoreML.h>
#include <dispatch/dispatch.h>

NSString *const MLModelErrorDomain = @"com.apple.CoreML";

static NSError *cannot(NSURL *url) {
    NSString *why = [NSString stringWithFormat:@"The model %@ cannot be used: there is nothing here to run models with.", url.lastPathComponent];
    return [NSError errorWithDomain:MLModelErrorDomain code:MLModelErrorGeneric userInfo:@{NSLocalizedDescriptionKey: why}];
}
static void later(void (^work)(void)) { dispatch_async(dispatch_get_global_queue(0, 0), work); }

@implementation MLCPUComputeDevice
@end
@implementation MLGPUComputeDevice
@end
@implementation MLNeuralEngineComputeDevice
@end

@implementation MLModelConfiguration
- (instancetype)init {
    if ((self = [super init])) _computeUnits = MLComputeUnitsAll;
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    MLModelConfiguration *c = [MLModelConfiguration new];
    c.computeUnits = _computeUnits;
    c.modelDisplayName = _modelDisplayName;
    c.functionName = _functionName;
    c.allowLowPrecisionAccumulationOnGPU = _allowLowPrecisionAccumulationOnGPU;
    c.preferredMetalDevice = _preferredMetalDevice;
    c.parameters = _parameters;
    return c;
}
@end
@implementation MLPredictionOptions
- (instancetype)init {
    if ((self = [super init])) _outputBackings = @{};
    return self;
}
@end

@implementation MLModel
+ (NSArray *)availableComputeDevices { return @[[MLCPUComputeDevice new]]; }
+ (instancetype)modelWithContentsOfURL:(NSURL *)url error:(NSError **)error {
    if (error) *error = cannot(url);
    return nil;
}
+ (instancetype)modelWithContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration error:(NSError **)error {
    return [self modelWithContentsOfURL:url error:error];
}
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration completionHandler:(void (^)(MLModel *, NSError *))handler {
    later(^{ handler(nil, cannot(url)); });
}
+ (NSURL *)compileModelAtURL:(NSURL *)url error:(NSError **)error {
    if (error) *error = cannot(url);
    return nil;
}
+ (void)compileModelAtURL:(NSURL *)url completionHandler:(void (^)(NSURL *, NSError *))handler { later(^{ handler(nil, cannot(url)); }); }
@end
@implementation MLComputePlan
+ (void)loadContentsOfURL:(NSURL *)url configuration:(MLModelConfiguration *)configuration completionHandler:(void (^)(MLComputePlan *, NSError *))handler {
    later(^{ handler(nil, cannot(url)); });
}
@end
